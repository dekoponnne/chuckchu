## 흔들림 (jiggle) bones: a spring on the bone tip. The tip chases where the animation puts it,
## lags behind when the parent moves, overshoots and settles. Editor-only: the result is baked into
## ordinary rotation keys, so engines and sprite sheets need nothing new.
##
## Bone setting (setup data, saved with the bone):  "jiggle": {"stiff": 0..1, "damp": 0..1, "grav": px}
##   stiff  how hard the tip is pulled to its animated spot each 1/60 s (low = loose, floppy)
##   damp   how much of its speed it loses each 1/60 s (low = wobbles longer)
##   grav   downward pull in px per 1/60 s² (hair, cloth: a little; 0 = none)
## The animated rotation keys the simulation chases are kept in anim["jiggle_src"][bone] once baked,
## so baking again starts from the hand-made keys and 되돌리기 can put them back.
extends RefCounted

const Chuckchu = preload("res://core/chuckchu.gd")

const STEP := 1.0 / 60.0
const DEFAULT := {"stiff": 0.18, "damp": 0.12, "grav": 0.0}


static func settings(b: Dictionary) -> Dictionary:
	var j = b.get("jiggle")
	if not (j is Dictionary):
		return {}
	var out := DEFAULT.duplicate()
	for k in out:
		out[k] = float(j.get(k, out[k]))
	return out


## Bones with 흔들림 on, parents first.
static func bones_of(rig: Dictionary) -> Array:
	var out: Array = []
	for b in rig["bones"]:
		if not settings(b).is_empty():
			out.append(b["name"])
	return out


## The animation as the simulation should chase it: hand-made rotation keys of jiggle bones
## (from jiggle_src when the animation was baked before).
static func target_anim(anim: Dictionary) -> Dictionary:
	var src: Dictionary = anim.get("jiggle_src", {})
	if src.is_empty():
		return anim
	var a := anim.duplicate(true)
	for bn in src:
		if not a["bones"].has(bn):
			a["bones"][bn] = {}
		if src[bn].is_empty():
			a["bones"][bn].erase("rot")
		else:
			a["bones"][bn]["rot"] = src[bn].duplicate(true)
	return a


## Live simulation state for one animation (used for the playback preview and for baking).
class Sim:
	var rig: Dictionary
	var anim: Dictionary
	var names: Array
	var cfg := {}
	var tip := {}    # bone -> Vector2 tip position
	var prev := {}   # bone -> Vector2 previous tip position
	var last_rot := {}

	func _init(r: Dictionary, a: Dictionary, bone_names: Array, bone_cfg: Dictionary) -> void:
		rig = r
		anim = a
		names = bone_names
		cfg = bone_cfg

	## Advances one 1/60 s step to time t and returns pose bones with jiggled rotations.
	func step(t: float) -> Dictionary:
		var pose: Dictionary = Chuckchu.sample_pose(rig, anim, t)["bones"]
		for bn in names:
			var g := Chuckchu.compute_globals(rig, pose)
			var b := Chuckchu.find_bone(rig, bn)
			var bg: Transform2D = g[bn]
			var pg: Transform2D = g[b["parent"]] if b["parent"] != "" and g.has(b["parent"]) else Transform2D.IDENTITY
			var o := bg.origin
			var axis := bg.x
			var length := maxf(1.0, float(b["length"]) * axis.length())
			var target := o + axis.normalized() * length
			if not tip.has(bn):
				tip[bn] = target
				prev[bn] = target
			var c: Dictionary = cfg[bn]
			var p: Vector2 = tip[bn]
			var v: Vector2 = (p - prev[bn]) * (1.0 - clampf(c["damp"], 0.0, 1.0))
			var np: Vector2 = p + v + (target - p) * clampf(c["stiff"], 0.001, 1.0) + Vector2(0, c["grav"])
			np = o + (np - o).normalized() * length if (np - o).length() > 0.0001 else target
			prev[bn] = p
			tip[bn] = np
			# back to a local rotation (degrees), kept next to the animated value
			var ga := (np - o).angle()
			var flip := -1.0 if pg.determinant() < 0.0 else 1.0
			var local := rad_to_deg((ga - pg.get_rotation()) * flip)
			var ref: float = pose[bn]["rot"]
			local = ref + wrapf(local - ref, -180.0, 180.0)
			pose[bn] = pose[bn].duplicate()
			pose[bn]["rot"] = local
			last_rot[bn] = local
		return pose


## A simulation chasing `anim` (pass target_anim(...) for an animation that may be baked).
static func new_sim(rig: Dictionary, anim: Dictionary) -> Sim:
	var names := bones_of(rig)
	var cfg := {}
	for bn in names:
		cfg[bn] = settings(Chuckchu.find_bone(rig, bn))
	return Sim.new(rig, anim, names, cfg)


## Rotation of every jiggle bone on every frame: bone -> [deg per frame 0..n]. Looping animations
## run a few laps first so the motion has settled and the last frame flows into the first.
static func simulate(rig: Dictionary, anim: Dictionary) -> Dictionary:
	var fps := float(rig["fps"])
	var n := Chuckchu.frame_count(rig, anim)
	var length := float(anim["length"])
	var sim := new_sim(rig, target_anim(anim))
	var out := {}
	for bn in sim.names:
		out[bn] = []
	if sim.names.is_empty():
		return out
	var laps := 4 if anim.get("loop", true) else 1
	var steps_per_lap := maxi(1, roundi(length / STEP))
	var t := 0.0
	var next_frame := 0
	for lap in laps:
		for s in steps_per_lap + (1 if lap == laps - 1 else 0):
			t = minf(s * STEP, length)
			var pose := sim.step(t)
			if lap == laps - 1:
				while next_frame <= n and next_frame / fps <= t + 0.0001:
					for bn in sim.names:
						out[bn].append(snappedf(float(pose[bn]["rot"]), 0.01))
					next_frame += 1
	for bn in sim.names:  # rounding at the very end
		while out[bn].size() < n + 1:
			out[bn].append(out[bn][out[bn].size() - 1])
	return out


## Writes the simulation into rotation keys (one per frame). The hand-made keys are kept in
## anim["jiggle_src"] the first time. Returns the baked bone names.
static func bake(rig: Dictionary, anim: Dictionary) -> Array:
	var res := simulate(rig, anim)
	if res.is_empty():
		return []
	var fps := float(rig["fps"])
	if not anim.has("jiggle_src"):
		anim["jiggle_src"] = {}
	for bn in res:
		if not anim["jiggle_src"].has(bn):
			var tr: Dictionary = anim["bones"].get(bn, {})
			anim["jiggle_src"][bn] = tr.get("rot", []).duplicate(true)
		if not anim["bones"].has(bn):
			anim["bones"][bn] = {}
		var keys: Array = []
		for f in res[bn].size():
			keys.append({"t": f / fps, "v": res[bn][f], "i": "linear"})
		if anim.get("loop", true) and keys.size() > 1:  # the settled lap: close the seam exactly
			keys[keys.size() - 1]["v"] = keys[0]["v"]
		anim["bones"][bn]["rot"] = keys
	return res.keys()


## Puts the hand-made rotation keys back. Returns false when nothing was baked.
static func unbake(anim: Dictionary) -> bool:
	var src: Dictionary = anim.get("jiggle_src", {})
	if src.is_empty():
		return false
	for bn in src:
		if not anim["bones"].has(bn):
			anim["bones"][bn] = {}
		if src[bn].is_empty():
			anim["bones"][bn].erase("rot")
			if anim["bones"][bn].is_empty():
				anim["bones"].erase(bn)
		else:
			anim["bones"][bn]["rot"] = src[bn].duplicate(true)
	anim.erase("jiggle_src")
	return true
