## Chuckchu core: the .chuckchu data format, math and animation sampling.
## Shared by the Chuckchu app and the Godot importer addon (copied there by tools/sync_addon).
## The rig is a plain Dictionary that maps 1:1 to the JSON file (see docs/FORMAT.md).
extends RefCounted

const VERSION := 1
const MAX_INFLUENCES := 4
const EPS := 0.0001
const INTERPS := ["linear", "step", "ease", "curve"]
## Bone tracks. scale_x / scale_y (numbers) are scale split into two tracks with their own keys;
## when present they win over that component of "scale".
const BONE_TRACKS := ["rot", "pos", "scale", "scale_x", "scale_y"]  # "curve": key also has "c": [x1, y1, x2, y2]


# ---------------------------------------------------------------- creation

static func new_rig() -> Dictionary:
	return {
		"format": "chuckchu", "version": VERSION, "name": "character",
		"ppu": 32.0, "fps": 12.0,
		"images": {}, "bones": [], "slots": [], "animations": {}, "sources": {},
	}


static func new_bone(bone_name: String, parent: String = "") -> Dictionary:
	return {"name": bone_name, "parent": parent, "x": 0.0, "y": 0.0, "rot": 0.0,
		"sx": 1.0, "sy": 1.0, "length": 16.0}


static func new_slot(slot_name: String, bone: String) -> Dictionary:
	return {"name": slot_name, "bone": bone, "attachment": "", "attachments": {}}


static func new_sprite_attachment(image: String) -> Dictionary:
	return {"type": "sprite", "image": image, "x": 0.0, "y": 0.0, "rot": 0.0, "sx": 1.0, "sy": 1.0}


static func new_animation(length: float = 1.0) -> Dictionary:
	return {"length": length, "loop": true, "stepped": false, "bones": {}, "slots": {}}


# ---------------------------------------------------------------- load / save

static func parse(text: String) -> Dictionary:
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	return normalize(data)


static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	return parse(FileAccess.get_file_as_string(path))


static func to_json(rig: Dictionary) -> String:
	return JSON.stringify(rig, "\t", false)


static func save_file(rig: Dictionary, path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_json(rig))
	f.close()
	return OK


## Fills defaults, fixes types (JSON numbers are floats) and orders bones parents-first.
static func normalize(r: Dictionary) -> Dictionary:
	var rig := new_rig()
	rig["name"] = str(r.get("name", "character"))
	rig["ppu"] = float(r.get("ppu", 32.0))
	rig["fps"] = max(1.0, float(r.get("fps", 12.0)))
	var imgs = r.get("images", {})
	if typeof(imgs) == TYPE_DICTIONARY:
		for k in imgs:
			rig["images"][str(k)] = str(imgs[k])

	var bones: Array = []
	for b in r.get("bones", []):
		var parent = b.get("parent", "")
		var nb := new_bone(str(b.get("name", "bone")), "" if parent == null else str(parent))
		for f in ["x", "y", "rot", "sx", "sy", "length"]:
			nb[f] = float(b.get(f, nb[f]))
		if typeof(b.get("color")) == TYPE_STRING and b["color"] != "":
			nb["color"] = b["color"]  # editor-only outline colour
		if typeof(b.get("jiggle")) == TYPE_DICTIONARY:  # editor-only 흔들림 settings (baked into rot keys)
			var j: Dictionary = b["jiggle"]
			nb["jiggle"] = {"stiff": float(j.get("stiff", 0.18)), "damp": float(j.get("damp", 0.12)), "grav": float(j.get("grav", 0.0))}
		bones.append(nb)
	rig["bones"] = sort_bones(bones)
	var bone_names := {}
	for b in rig["bones"]:
		bone_names[b["name"]] = true

	for s in r.get("slots", []):
		var bone := str(s.get("bone", ""))
		if not bone_names.has(bone) and rig["bones"].size() > 0:
			bone = rig["bones"][0]["name"]
		var ns := new_slot(str(s.get("name", "slot")), bone)
		ns["attachment"] = "" if s.get("attachment") == null else str(s.get("attachment"))
		var atts = s.get("attachments", {})
		for an in atts:
			ns["attachments"][str(an)] = normalize_attachment(atts[an], bone, bone_names)
		if ns["attachment"] != "" and not ns["attachments"].has(ns["attachment"]):
			ns["attachment"] = ""
		if typeof(s.get("color")) == TYPE_STRING and s["color"] != "":
			ns["color"] = s["color"]  # editor-only outline colour
		rig["slots"].append(ns)

	var anims = r.get("animations", {})
	for an in anims:
		rig["animations"][str(an)] = normalize_animation(anims[an])
	# normal maps / light masks per image (written by the tool, used by importers)
	for key in ["normals", "masks"]:
		var m = r.get(key, {})
		if typeof(m) == TYPE_DICTIONARY and not m.is_empty():
			rig[key] = {}
			for k in m:
				if rig["images"].has(str(k)):
					rig[key][str(k)] = str(m[k])
	# editor-only lighting settings (preview light, per-part generator settings)
	if typeof(r.get("lighting")) == TYPE_DICTIONARY:
		rig["lighting"] = r["lighting"]
	# editor-only: outline items hidden on the canvas ("bone:name" / "slot:name"). Importers ignore it.
	if typeof(r.get("hidden")) == TYPE_ARRAY:
		rig["hidden"] = []
		for k in r["hidden"]:
			rig["hidden"].append(str(k))
	# editor-only: outline items locked against canvas clicks in setup mode. Importers ignore it.
	if typeof(r.get("locked")) == TYPE_ARRAY:
		rig["locked"] = []
		for k in r["locked"]:
			rig["locked"].append(str(k))
	# editor-only: where each image came from (for live reload). Importers ignore it.
	var srcs = r.get("sources", {})
	if typeof(srcs) == TYPE_DICTIONARY:
		for k in srcs:
			if rig["images"].has(str(k)) and typeof(srcs[k]) == TYPE_DICTIONARY:
				rig["sources"][str(k)] = srcs[k]
	return rig


static func normalize_attachment(a: Dictionary, slot_bone: String, bone_names: Dictionary) -> Dictionary:
	var t := str(a.get("type", "sprite"))
	if t == "mesh":
		var m := {"type": "mesh", "image": str(a.get("image", "")),
			"verts": _floats(a.get("verts", [])), "uvs": _floats(a.get("uvs", [])),
			"tris": _ints(a.get("tris", [])), "weights": []}
		var n := int(m["verts"].size() / 2.0)
		var wsrc: Array = a.get("weights", [])
		for i in n:
			var wl: Array = wsrc[i] if i < wsrc.size() else []
			m["weights"].append(normalize_weights(wl, slot_bone, bone_names))
		if a.has("grid"):
			m["grid"] = int(a["grid"])
		if a.has("from_sprite") and typeof(a["from_sprite"]) == TYPE_DICTIONARY:
			m["from_sprite"] = normalize_attachment(a["from_sprite"], slot_bone, bone_names)
		return m
	var s := new_sprite_attachment(str(a.get("image", "")))
	for f in ["x", "y", "rot", "sx", "sy"]:
		s[f] = float(a.get(f, s[f]))
	return s


## Keeps at most MAX_INFLUENCES known bones, sum = 1. Empty -> slot bone with weight 1.
static func normalize_weights(wl: Array, slot_bone: String, bone_names: Dictionary) -> Array:
	var pairs: Array = []
	for p in wl:
		if p is Array and p.size() >= 2 and bone_names.has(str(p[0])) and float(p[1]) > 0.0005:
			pairs.append([str(p[0]), float(p[1])])
	pairs.sort_custom(func(a, b): return a[1] > b[1])
	if pairs.size() > MAX_INFLUENCES:
		pairs.resize(MAX_INFLUENCES)
	var total := 0.0
	for p in pairs:
		total += p[1]
	if total <= EPS:
		return [[slot_bone, 1.0]] if slot_bone != "" else []
	for p in pairs:
		p[1] = p[1] / total
	return pairs


static func normalize_animation(a: Dictionary) -> Dictionary:
	var na := new_animation(max(0.01, float(a.get("length", 1.0))))
	na["loop"] = bool(a.get("loop", true))
	na["stepped"] = bool(a.get("stepped", false))
	var bones = a.get("bones", {})
	for bn in bones:
		var tr := {}
		for prop in BONE_TRACKS:
			if bones[bn].has(prop):
				tr[prop] = _norm_keys(bones[bn][prop], prop)
		na["bones"][str(bn)] = tr
	var slots = a.get("slots", {})
	for sn in slots:
		var tr := {}
		for prop in ["attachment", "order"]:
			if slots[sn].has(prop):
				tr[prop] = _norm_keys(slots[sn][prop], prop)
		na["slots"][str(sn)] = tr
	# editor-only: hand-made rotation keys of 흔들림 bones from before baking (engines ignore it)
	var src = a.get("jiggle_src", {})
	if typeof(src) == TYPE_DICTIONARY and not src.is_empty():
		na["jiggle_src"] = {}
		for bn in src:
			na["jiggle_src"][str(bn)] = _norm_keys(src[bn], "rot") if src[bn] is Array else []
	return na


static func _norm_keys(keys: Array, prop: String) -> Array:
	var out: Array = []
	for k in keys:
		var v = k.get("v")
		match prop:
			"rot", "scale_x", "scale_y":
				v = float(v)
			"pos", "scale":
				v = [float(v[0]), float(v[1])]
			"attachment":
				v = "" if v == null else str(v)
			"order":
				v = int(v)
		var interp := str(k.get("i", "linear"))
		if not (interp in INTERPS):
			interp = "linear"
		var nk := {"t": float(k.get("t", 0.0)), "v": v, "i": interp}
		if interp == "curve":
			var c = k.get("c")
			if c is Array and c.size() == 4:
				nk["c"] = [clampf(float(c[0]), 0.0, 1.0), float(c[1]), clampf(float(c[2]), 0.0, 1.0), float(c[3])]
			else:
				nk["i"] = "linear"
		out.append(nk)
	out.sort_custom(func(a, b): return a["t"] < b["t"])
	return out


static func _floats(a: Array) -> Array:
	var out: Array = []
	for v in a:
		out.append(float(v))
	return out


static func _ints(a: Array) -> Array:
	var out: Array = []
	for v in a:
		out.append(int(v))
	return out


static func sort_bones(bones: Array) -> Array:
	var names := {}
	for b in bones:
		names[b["name"]] = true
	for b in bones:
		if b["parent"] != "" and (not names.has(b["parent"]) or b["parent"] == b["name"]):
			b["parent"] = ""
	var out: Array = []
	var placed := {}
	var remaining := bones.duplicate()
	while remaining.size() > 0:
		var progress := false
		for b in remaining.duplicate():
			if b["parent"] == "" or placed.has(b["parent"]):
				out.append(b)
				placed[b["name"]] = true
				remaining.erase(b)
				progress = true
		if not progress:  # cycle: break it
			remaining[0]["parent"] = ""
	return out


# ---------------------------------------------------------------- lookups

static func find_bone(rig: Dictionary, bone_name: String) -> Dictionary:
	for b in rig["bones"]:
		if b["name"] == bone_name:
			return b
	return {}


static func find_slot(rig: Dictionary, slot_name: String) -> Dictionary:
	for s in rig["slots"]:
		if s["name"] == slot_name:
			return s
	return {}


static func slot_index(rig: Dictionary, slot_name: String) -> int:
	for i in rig["slots"].size():
		if rig["slots"][i]["name"] == slot_name:
			return i
	return -1


# ---------------------------------------------------------------- math

static func local_xf(p: Dictionary) -> Transform2D:
	return Transform2D(deg_to_rad(float(p["rot"])), Vector2(float(p["sx"]), float(p["sy"])), 0.0,
		Vector2(float(p["x"]), float(p["y"])))


## Writes x, y, rot, sx, sy of a transform into dict d (rot in degrees).
static func xf_to_dict(xf: Transform2D, d: Dictionary) -> void:
	d["x"] = xf.origin.x
	d["y"] = xf.origin.y
	d["rot"] = rad_to_deg(xf.get_rotation())
	var s := xf.get_scale()
	d["sx"] = s.x
	d["sy"] = s.y


## pose_bones: bone name -> {x, y, rot, sx, sy}. Missing bones use their setup values.
static func compute_globals(rig: Dictionary, pose_bones: Dictionary = {}) -> Dictionary:
	var g := {}
	for b in rig["bones"]:
		var p = pose_bones.get(b["name"], b)
		var xf := local_xf(p)
		if b["parent"] != "" and g.has(b["parent"]):
			xf = g[b["parent"]] * xf
		g[b["name"]] = xf
	return g


## Skinned mesh vertices in skeleton space.
static func skin_mesh(att: Dictionary, slot_bone: String, rest_g: Dictionary, pose_g: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var verts: Array = att["verts"]
	var weights: Array = att["weights"]
	var n := int(verts.size() / 2.0)
	var cache := {}
	for i in n:
		var v := Vector2(verts[i * 2], verts[i * 2 + 1])
		var acc := Vector2.ZERO
		var tw := 0.0
		var wl: Array = weights[i] if i < weights.size() else []
		for pair in wl:
			var bn: String = pair[0]
			if not pose_g.has(bn):
				continue
			if not cache.has(bn):
				cache[bn] = pose_g[bn] * rest_g[bn].affine_inverse()
			var m: Transform2D = cache[bn]
			acc += (m * v) * float(pair[1])
			tw += float(pair[1])
		if tw <= EPS:
			if pose_g.has(slot_bone):
				acc = (pose_g[slot_bone] * rest_g[slot_bone].affine_inverse()) * v
			else:
				acc = v
		else:
			acc /= tw
		out.append(acc)
	return out


# ---------------------------------------------------------------- sampling

static func ease_inout(x: float) -> float:
	if x < 0.5:
		return 2.0 * x * x
	return 1.0 - 2.0 * (1.0 - x) * (1.0 - x)


## Cubic bezier easing like CSS cubic-bezier(x1, y1, x2, y2): curve from (0,0) to (1,1); x is
## time, y is progress (may go below 0 / above 1 for overshoot).
static func bezier_ease(x: float, c: Array) -> float:
	var x1 := float(c[0])
	var y1 := float(c[1])
	var x2 := float(c[2])
	var y2 := float(c[3])
	var s := x
	for i in 8:  # Newton
		var bx := _bez(s, x1, x2) - x
		if absf(bx) < 0.00001:
			return _bez(s, y1, y2)
		var d := _bez_d(s, x1, x2)
		if absf(d) < 0.000001:
			break
		s = clampf(s - bx / d, 0.0, 1.0)
	var lo := 0.0
	var hi := 1.0
	s = x
	for i in 30:  # bisection fallback
		var bx := _bez(s, x1, x2)
		if absf(bx - x) < 0.00001:
			break
		if bx < x:
			lo = s
		else:
			hi = s
		s = (lo + hi) * 0.5
	return _bez(s, y1, y2)


static func _bez(s: float, p1: float, p2: float) -> float:
	var u := 1.0 - s
	return 3.0 * u * u * s * p1 + 3.0 * u * s * s * p2 + s * s * s


static func _bez_d(s: float, p1: float, p2: float) -> float:
	var u := 1.0 - s
	return 3.0 * u * u * p1 + 6.0 * u * s * (p2 - p1) + 3.0 * s * s * (1.0 - p2)


static func lerp_value(a, b, f: float):
	if a is Array:
		var out: Array = []
		for i in a.size():
			out.append(lerpf(float(a[i]), float(b[i]), f))
		return out
	if a is float or a is int:
		return lerpf(float(a), float(b), f)
	return a


## Value of a key list at time t. discrete=true forces step interpolation.
static func sample_keys(keys: Array, t: float, fallback, discrete: bool = false):
	if keys.is_empty():
		return fallback
	if t <= float(keys[0]["t"]) + EPS:
		return keys[0]["v"]
	for k in range(keys.size() - 1):
		var a: Dictionary = keys[k]
		var b: Dictionary = keys[k + 1]
		if t < float(b["t"]) - EPS:
			var interp: String = a.get("i", "linear")
			if discrete or interp == "step":
				return a["v"]
			var f: float = (t - float(a["t"])) / maxf(float(b["t"]) - float(a["t"]), EPS)
			if interp == "ease":
				f = ease_inout(f)
			elif interp == "curve" and a.has("c"):
				f = bezier_ease(f, a["c"])
			return lerp_value(a["v"], b["v"], f)
	return keys[keys.size() - 1]["v"]


## Sample time after applying "stepped" (pixel-style frame holding).
static func anim_time(rig: Dictionary, anim: Dictionary, t: float) -> float:
	if anim.get("stepped", false):
		var fps := float(rig["fps"])
		return floor(t * fps + 0.001) / fps
	return t


static func frame_count(rig: Dictionary, anim: Dictionary) -> int:
	return maxi(1, int(round(float(anim["length"]) * float(rig["fps"]))))


static func setup_pose(rig: Dictionary) -> Dictionary:
	var pose := {"bones": {}, "slots": {}}
	for b in rig["bones"]:
		pose["bones"][b["name"]] = {"x": b["x"], "y": b["y"], "rot": b["rot"], "sx": b["sx"], "sy": b["sy"]}
	var i := 0
	for s in rig["slots"]:
		pose["slots"][s["name"]] = {"attachment": s["attachment"], "order": i}
		i += 1
	return pose


## Full pose at time t: {"bones": {name: {x,y,rot,sx,sy}}, "slots": {name: {attachment, order}}}
static func sample_pose(rig: Dictionary, anim: Dictionary, t: float) -> Dictionary:
	var pose := setup_pose(rig)
	if anim.is_empty():
		return pose
	t = anim_time(rig, anim, t)
	for bn in anim["bones"]:
		if not pose["bones"].has(bn):
			continue
		var p: Dictionary = pose["bones"][bn]
		var tr: Dictionary = anim["bones"][bn]
		if tr.has("rot") and tr["rot"].size() > 0:
			p["rot"] = sample_keys(tr["rot"], t, p["rot"])
		if tr.has("pos") and tr["pos"].size() > 0:
			var v = sample_keys(tr["pos"], t, [p["x"], p["y"]])
			p["x"] = v[0]
			p["y"] = v[1]
		if tr.has("scale") and tr["scale"].size() > 0:
			var v = sample_keys(tr["scale"], t, [p["sx"], p["sy"]])
			p["sx"] = v[0]
			p["sy"] = v[1]
		if tr.has("scale_x") and tr["scale_x"].size() > 0:
			p["sx"] = sample_keys(tr["scale_x"], t, p["sx"])
		if tr.has("scale_y") and tr["scale_y"].size() > 0:
			p["sy"] = sample_keys(tr["scale_y"], t, p["sy"])
	for sn in anim["slots"]:
		if not pose["slots"].has(sn):
			continue
		var p: Dictionary = pose["slots"][sn]
		var tr: Dictionary = anim["slots"][sn]
		if tr.has("attachment") and tr["attachment"].size() > 0:
			p["attachment"] = sample_keys(tr["attachment"], t, p["attachment"], true)
		if tr.has("order") and tr["order"].size() > 0:
			p["order"] = int(sample_keys(tr["order"], t, p["order"], true))
	return pose


# ---------------------------------------------------------------- keys

static func find_key(keys: Array, t: float) -> int:
	for i in keys.size():
		if absf(float(keys[i]["t"]) - t) < 0.0005:
			return i
	return -1


## interp "" keeps the key's interpolation; "curve" needs curve = [x1, y1, x2, y2].
static func set_key(keys: Array, t: float, v, interp: String = "", curve: Array = []) -> void:
	var i := find_key(keys, t)
	if i >= 0:
		keys[i]["v"] = v
		if interp != "":
			keys[i]["i"] = interp
			if interp == "curve" and curve.size() == 4:
				keys[i]["c"] = curve.duplicate()
			elif interp != "curve":
				keys[i].erase("c")
		return
	var k := {"t": t, "v": v, "i": interp if interp != "" else "linear"}
	if interp == "curve":
		if curve.size() == 4:
			k["c"] = curve.duplicate()
		else:
			k["i"] = "linear"
	keys.append(k)
	keys.sort_custom(func(a, b): return a["t"] < b["t"])


## Absolute path of an image entry, resolved against the .chuckchu folder.
static func image_path(rig: Dictionary, image: String, base_dir: String) -> String:
	var rel := str(rig["images"].get(image, ""))
	if rel == "":
		return ""
	if rel.is_absolute_path():
		return rel
	return base_dir.path_join(rel)
