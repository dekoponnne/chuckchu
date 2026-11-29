## Editor-only rig operations (rename, reparent, delete, keys, IK). Static helpers over the rig Dictionary.
extends RefCounted

const Chuckchu = preload("res://core/chuckchu.gd")


static func clean_name(s: String) -> String:
	var out := s.strip_edges()
	for c in [".", ":", "@", "/", "\"", "%", "\\"]:
		out = out.replace(c, "_")
	return out if out != "" else "item"


static func unique_name(existing: Array, base: String) -> String:
	base = clean_name(base)
	if not base in existing:
		return base
	var i := 2
	while (base + "_" + str(i)) in existing:
		i += 1
	return base + "_" + str(i)


static func bone_names(rig: Dictionary) -> Array:
	var out: Array = []
	for b in rig["bones"]:
		out.append(b["name"])
	return out


static func slot_names(rig: Dictionary) -> Array:
	var out: Array = []
	for s in rig["slots"]:
		out.append(s["name"])
	return out


static func is_descendant(rig: Dictionary, bone: String, maybe_ancestor: String) -> bool:
	var cur := bone
	var guard := 0
	while cur != "" and guard < 1000:
		if cur == maybe_ancestor:
			return true
		cur = Chuckchu.find_bone(rig, cur).get("parent", "")
		guard += 1
	return false


static func bone_depth(rig: Dictionary, bone: String) -> int:
	var d := 0
	var cur: String = Chuckchu.find_bone(rig, bone).get("parent", "")
	while cur != "" and d < 1000:
		d += 1
		cur = Chuckchu.find_bone(rig, cur).get("parent", "")
	return d


# ---------------------------------------------------------------- bones

## Creates a bone from a global start/end point. Returns its name.
static func add_bone(rig: Dictionary, parent: String, from: Vector2, to: Vector2) -> String:
	var g := Chuckchu.compute_globals(rig)
	var name := unique_name(bone_names(rig), "bone")
	var b := Chuckchu.new_bone(name, parent)
	var origin := from
	var rot := (to - from).angle()
	var scale := 1.0
	if parent != "" and g.has(parent):
		var pg: Transform2D = g[parent]
		origin = pg.affine_inverse() * from
		rot -= pg.get_rotation()
		scale = absf(pg.get_scale().x)
	b["x"] = snappedf(origin.x, 0.01)
	b["y"] = snappedf(origin.y, 0.01)
	b["rot"] = snappedf(rad_to_deg(rot), 0.01)
	b["length"] = maxf(1.0, snappedf(from.distance_to(to) / maxf(0.001, scale), 0.01))
	rig["bones"].append(b)
	return name


static func rename_bone(rig: Dictionary, old: String, new_name: String) -> String:
	new_name = clean_name(new_name)
	if new_name == old:
		return old
	new_name = unique_name(bone_names(rig), new_name)
	for b in rig["bones"]:
		if b["name"] == old:
			b["name"] = new_name
		if b["parent"] == old:
			b["parent"] = new_name
	for s in rig["slots"]:
		if s["bone"] == old:
			s["bone"] = new_name
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			if a["type"] == "mesh":
				for wl in a["weights"]:
					for p in wl:
						if p[0] == old:
							p[0] = new_name
	for an in rig["animations"]:
		var anim: Dictionary = rig["animations"][an]
		if anim["bones"].has(old):
			anim["bones"][new_name] = anim["bones"][old]
			anim["bones"].erase(old)
	return new_name


## Changes parent while keeping the bone where it is on screen.
static func reparent_bone(rig: Dictionary, bone: String, new_parent: String) -> bool:
	if new_parent != "" and is_descendant(rig, new_parent, bone):
		return false
	var g := Chuckchu.compute_globals(rig)
	var b := Chuckchu.find_bone(rig, bone)
	var local: Transform2D = g[bone]
	if new_parent != "":
		local = g[new_parent].affine_inverse() * g[bone]
	Chuckchu.xf_to_dict(local, b)
	b["parent"] = new_parent
	rig["bones"] = Chuckchu.sort_bones(rig["bones"])
	return true


## Deletes a bone; children and slots move to its parent (keeping their screen position).
static func delete_bone(rig: Dictionary, bone: String) -> String:
	var b := Chuckchu.find_bone(rig, bone)
	if b.is_empty():
		return ""
	var parent: String = b["parent"]
	var has_slots := false
	for s in rig["slots"]:
		if s["bone"] == bone:
			has_slots = true
	var heir := parent
	if parent == "" and has_slots:
		for c in rig["bones"]:
			if c["parent"] == bone:
				heir = c["name"]
				break
		if heir == "":
			for c in rig["bones"]:
				if c["parent"] == "" and c["name"] != bone:
					heir = c["name"]
					break
		if heir == "":
			return "본이 하나뿐이고 이미지가 붙어 있어서 지울 수 없어요. 먼저 다른 본을 만들어 주세요."
	for c in rig["bones"].duplicate():
		if c["parent"] == bone:
			reparent_bone(rig, c["name"], parent)
	for s in rig["slots"]:
		if s["bone"] == bone:
			set_slot_bone(rig, s["name"], heir)
	for s in rig["slots"]:
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			if a["type"] == "mesh":
				for i in a["weights"].size():
					var wl: Array = a["weights"][i]
					var keep: Array = []
					for p in wl:
						if p[0] != bone:
							keep.append(p)
					a["weights"][i] = keep
	rig["bones"].erase(b)
	var names := {}
	for x in rig["bones"]:
		names[x["name"]] = true
	for s in rig["slots"]:
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			if a["type"] == "mesh":
				for i in a["weights"].size():
					a["weights"][i] = Chuckchu.normalize_weights(a["weights"][i], s["bone"], names)
	for an in rig["animations"]:
		rig["animations"][an]["bones"].erase(bone)
	return ""


# ---------------------------------------------------------------- slots

## Moves a slot to another bone keeping sprite attachments where they are on screen.
static func set_slot_bone(rig: Dictionary, slot: String, bone: String) -> void:
	var s := Chuckchu.find_slot(rig, slot)
	if s.is_empty() or s["bone"] == bone:
		return
	var g := Chuckchu.compute_globals(rig)
	var old_g: Transform2D = g.get(s["bone"], Transform2D.IDENTITY)
	var new_g: Transform2D = g.get(bone, Transform2D.IDENTITY)
	for an in s["attachments"]:
		var a: Dictionary = s["attachments"][an]
		if a["type"] == "sprite":
			Chuckchu.xf_to_dict(new_g.affine_inverse() * old_g * Chuckchu.local_xf(a), a)
	s["bone"] = bone


static func rename_slot(rig: Dictionary, old: String, new_name: String) -> String:
	new_name = clean_name(new_name)
	if new_name == old:
		return old
	new_name = unique_name(slot_names(rig), new_name)
	Chuckchu.find_slot(rig, old)["name"] = new_name
	for an in rig["animations"]:
		var anim: Dictionary = rig["animations"][an]
		if anim["slots"].has(old):
			anim["slots"][new_name] = anim["slots"][old]
			anim["slots"].erase(old)
	return new_name


static func delete_slot(rig: Dictionary, slot: String) -> void:
	var s := Chuckchu.find_slot(rig, slot)
	rig["slots"].erase(s)
	for an in rig["animations"]:
		rig["animations"][an]["slots"].erase(slot)


static func move_slot(rig: Dictionary, slot: String, delta: int) -> void:
	var i := Chuckchu.slot_index(rig, slot)
	var j := i + delta
	if i < 0 or j < 0 or j >= rig["slots"].size():
		return
	var tmp = rig["slots"][i]
	rig["slots"][i] = rig["slots"][j]
	rig["slots"][j] = tmp


## Moves a slot to array index `to` (0 = drawn first / at the back). Returns true if it moved.
static func move_slot_to(rig: Dictionary, slot: String, to: int) -> bool:
	var i := Chuckchu.slot_index(rig, slot)
	if i < 0:
		return false
	to = clampi(to, 0, rig["slots"].size() - 1)
	if to == i:
		return false
	var s = rig["slots"][i]
	rig["slots"].remove_at(i)
	rig["slots"].insert(to, s)
	return true


## Attaches every sprite slot to the bone nearest to its image center. Returns how many slots were bound.
static func auto_bind_slots(rig: Dictionary) -> int:
	var g := Chuckchu.compute_globals(rig)
	var count := 0
	for s in rig["slots"]:
		var a: Dictionary = s["attachments"].get(s["attachment"], {})
		if a.is_empty() or a["type"] != "sprite":
			continue
		var center := (sprite_global(rig, s, a, g)).origin
		var best := ""
		var best_d := INF
		for b in rig["bones"]:
			var bg: Transform2D = g[b["name"]]
			var tip := bg * Vector2(float(b["length"]), 0.0)
			var ab := tip - bg.origin
			var t := 0.0
			if ab.length_squared() > 0.0001:
				t = clampf((center - bg.origin).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var d := center.distance_to(bg.origin + ab * t)
			if d < best_d - 0.01:
				best_d = d
				best = b["name"]
		if best != "":
			set_slot_bone(rig, s["name"], best)
			count += 1
	return count


## Global transform of a sprite attachment at the given bone globals.
static func sprite_global(rig: Dictionary, slot: Dictionary, att: Dictionary, globals: Dictionary) -> Transform2D:
	var bg: Transform2D = globals.get(slot["bone"], Transform2D.IDENTITY)
	return bg * Chuckchu.local_xf(att)


# ---------------------------------------------------------------- animation keys

## True when this bone's scale is keyed as two tracks (scale_x / scale_y) in this animation.
static func is_scale_split(anim: Dictionary, bone: String) -> bool:
	var tr := item_tracks(anim, "bone", bone)
	return tr.has("scale_x") or tr.has("scale_y")


## "scale" keys -> separate scale_x / scale_y keys (same times, interpolation and curves).
static func split_scale(anim: Dictionary, bone: String) -> void:
	var xs := track(anim, "bone", bone, "scale_x")
	var ys := track(anim, "bone", bone, "scale_y")
	var tr: Dictionary = anim["bones"][bone]
	for k in tr.get("scale", []):
		for pair in [[xs, 0], [ys, 1]]:
			var nk: Dictionary = k.duplicate(true)
			nk["v"] = float(k["v"][pair[1]])
			pair[0].append(nk)
	tr.erase("scale")


## scale_x / scale_y keys -> one "scale" track: a key on every frame either had, holding the
## values the split tracks give there. A key takes its interpolation from the X key, else the Y key.
static func merge_scale(anim: Dictionary, bone: String, fps: float, setup_sx: float, setup_sy: float) -> void:
	var tr := item_tracks(anim, "bone", bone)
	var xs: Array = tr.get("scale_x", [])
	var ys: Array = tr.get("scale_y", [])
	var base: Array = tr.get("scale", [])
	var frames := {}
	for k in xs + ys + base:
		frames[int(round(float(k["t"]) * fps))] = true
	var fl := frames.keys()
	fl.sort()
	var out: Array = []
	for f in fl:
		var t: float = f / fps
		var b = Chuckchu.sample_keys(base, t, [setup_sx, setup_sy]) if base.size() > 0 else [setup_sx, setup_sy]
		var v := [Chuckchu.sample_keys(xs, t, b[0]) if xs.size() > 0 else b[0], Chuckchu.sample_keys(ys, t, b[1]) if ys.size() > 0 else b[1]]
		var nk := {"t": t, "v": v, "i": "linear"}
		for src in [xs, ys, base]:
			var i := Chuckchu.find_key(src, t)
			if i >= 0:
				nk["i"] = src[i]["i"]
				if src[i].has("c"):
					nk["c"] = src[i]["c"].duplicate()
				break
		out.append(nk)
	tr.erase("scale_x")
	tr.erase("scale_y")
	if out.is_empty():
		tr.erase("scale")
	else:
		anim["bones"][bone]["scale"] = out


static func track(anim: Dictionary, kind: String, item: String, prop: String) -> Array:
	var group: Dictionary = anim["bones"] if kind == "bone" else anim["slots"]
	if not group.has(item):
		group[item] = {}
	if not group[item].has(prop):
		group[item][prop] = []
	return group[item][prop]


static func item_tracks(anim: Dictionary, kind: String, item: String) -> Dictionary:
	var group: Dictionary = anim["bones"] if kind == "bone" else anim["slots"]
	return group.get(item, {})


## Frame numbers that hold a key for this row.
static func key_frames(anim: Dictionary, kind: String, item: String, fps: float) -> Array:
	var frames := {}
	var tr := item_tracks(anim, kind, item)
	for prop in tr:
		for k in tr[prop]:
			frames[int(round(float(k["t"]) * fps))] = true
	var out := frames.keys()
	out.sort()
	return out


static func delete_keys(anim: Dictionary, kind: String, item: String, t: float) -> void:
	var tr := item_tracks(anim, kind, item)
	for prop in tr.keys():
		var i := Chuckchu.find_key(tr[prop], t)
		if i >= 0:
			tr[prop].remove_at(i)
		if tr[prop].is_empty():
			tr.erase(prop)
	var group: Dictionary = anim["bones"] if kind == "bone" else anim["slots"]
	if group.has(item) and group[item].is_empty():
		group.erase(item)


static func move_keys(anim: Dictionary, kind: String, item: String, t_from: float, t_to: float) -> void:
	var tr := item_tracks(anim, kind, item)
	for prop in tr:
		var i := Chuckchu.find_key(tr[prop], t_from)
		if i < 0:
			continue
		var k: Dictionary = tr[prop][i]
		tr[prop].remove_at(i)
		Chuckchu.set_key(tr[prop], t_to, k["v"], k["i"])


static func set_interp(anim: Dictionary, kind: String, item: String, t: float, interp: String) -> void:
	var tr := item_tracks(anim, kind, item)
	for prop in tr:
		var i := Chuckchu.find_key(tr[prop], t)
		if i >= 0:
			tr[prop][i]["i"] = interp


static func interp_at(anim: Dictionary, kind: String, item: String, t: float) -> String:
	var tr := item_tracks(anim, kind, item)
	for prop in tr:
		var i := Chuckchu.find_key(tr[prop], t)
		if i >= 0:
			return tr[prop][i]["i"]
	return ""


## Writes keys for every property of an item using its current pose values.
static func key_all(anim: Dictionary, kind: String, item: String, pose: Dictionary, t: float, interp: String) -> void:
	if kind == "bone":
		var p: Dictionary = pose["bones"][item]
		var scales := [["scale_x", p["sx"]], ["scale_y", p["sy"]]] if is_scale_split(anim, item) else [["scale", [p["sx"], p["sy"]]]]
		for pr in [["rot", p["rot"]], ["pos", [p["x"], p["y"]]]] + scales:
			var tr := track(anim, "bone", item, pr[0])
			# an existing key keeps its interpolation (and curve)
			Chuckchu.set_key(tr, t, pr[1], "" if Chuckchu.find_key(tr, t) >= 0 else interp)
	else:
		var p: Dictionary = pose["slots"][item]
		Chuckchu.set_key(track(anim, "slot", item, "attachment"), t, p["attachment"], "step")


## Copy of every key at time t: [{kind, item, prop, key}]
static func copy_frame(anim: Dictionary, t: float) -> Array:
	var out: Array = []
	for kind in ["bone", "slot"]:
		var group: Dictionary = anim["bones"] if kind == "bone" else anim["slots"]
		for item in group:
			for prop in group[item]:
				var i := Chuckchu.find_key(group[item][prop], t)
				if i >= 0:
					out.append({"kind": kind, "item": item, "prop": prop, "key": group[item][prop][i].duplicate(true)})
	return out


static func paste_frame(anim: Dictionary, clip: Array, t: float) -> void:
	for c in clip:
		var k: Dictionary = c["key"]
		Chuckchu.set_key(track(anim, c["kind"], c["item"], c["prop"]), t, k["v"] if not k["v"] is Array else k["v"].duplicate(), k["i"])


static func delete_frame(anim: Dictionary, t: float) -> void:
	for kind in ["bone", "slot"]:
		var group: Dictionary = anim["bones"] if kind == "bone" else anim["slots"]
		for item in group.keys():
			delete_keys(anim, kind, item, t)


# ---------------------------------------------------------------- IK

static func _nearest_angle(deg: float, ref: float) -> float:
	return ref + wrapf(deg - ref, -180.0, 180.0)


## Two-bone IK (bone + its parent) toward a global target, or a simple aim when the bone has no parent.
## Returns {bone_name: new local rot (deg)}.
static func solve_ik(rig: Dictionary, pose_bones: Dictionary, bone: String, target: Vector2) -> Dictionary:
	var b := Chuckchu.find_bone(rig, bone)
	if b.is_empty():
		return {}
	var g := Chuckchu.compute_globals(rig, pose_bones)
	var pb: Dictionary = pose_bones.get(bone, b)
	var a_name: String = b["parent"]
	var bg: Transform2D = g[bone]
	if a_name == "":
		var desired := rad_to_deg((target - bg.origin).angle())
		return {bone: _nearest_angle(desired, float(pb["rot"]))}
	var ag: Transform2D = g[a_name]
	var pa: Dictionary = pose_bones.get(a_name, Chuckchu.find_bone(rig, a_name))
	var a_parent: String = Chuckchu.find_bone(rig, a_name)["parent"]
	var a_parent_rot := 0.0
	if a_parent != "":
		a_parent_rot = g[a_parent].get_rotation()
	var p0 := ag.origin
	var joint := bg.origin
	var l1 := p0.distance_to(joint)
	var tip := bg * Vector2(float(b["length"]), 0.0)
	var l2 := joint.distance_to(tip)
	if l1 < 0.01 or l2 < 0.01:
		var d1 := rad_to_deg((target - bg.origin).angle() - ag.get_rotation())
		return {bone: _nearest_angle(d1, float(pb["rot"]))}
	var d := clampf(p0.distance_to(target), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var base := (target - p0).angle()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var alpha := acos(cos_a)
	var bend := (joint - p0).cross(tip - joint)
	var theta1 := base - alpha if bend >= 0.0 else base + alpha
	# angle of the child's origin inside the parent's frame
	var phi := (ag.basis_xform(Vector2(float(pb["x"]), float(pb["y"])))).angle() - ag.get_rotation()
	var a_global := theta1 - phi
	var new_joint := p0 + Vector2.from_angle(theta1) * l1
	var theta2 := (target - new_joint).angle()
	var a_local := rad_to_deg(a_global - a_parent_rot)
	var b_local := rad_to_deg(theta2 - a_global)
	return {
		a_name: _nearest_angle(a_local, float(pa["rot"])),
		bone: _nearest_angle(b_local, float(pb["rot"])),
	}


# ---------------------------------------------------------------- 좌우 대칭 (mirror)

## Side tokens, tried in this order; the first kind found in a name is swapped everywhere in it.
## [regex, {token: opposite}]
const _SIDE_RULES := [
	["(?<=^|[_\\- ])(l|r|L|R)(?=$|[_\\- 0-9])", {"l": "r", "r": "l", "L": "R", "R": "L"}],
	["left|right|Left|Right|LEFT|RIGHT", {"left": "right", "right": "left", "Left": "Right", "Right": "Left", "LEFT": "RIGHT", "RIGHT": "LEFT"}],
	["왼쪽|오른쪽|왼|오른", {"왼쪽": "오른쪽", "오른쪽": "왼쪽", "왼": "오른", "오른": "왼"}],
	["(?<=^|[_\\- ])(좌|우)(?=$|[_\\- 0-9])", {"좌": "우", "우": "좌"}],
	["(?<=[a-z0-9])(L|R)(?=$|[A-Z_0-9])", {"L": "R", "R": "L"}],
	["(?<=[_\\- ])(1|2)(?=$|[_\\- ])", {"1": "2", "2": "1"}],
]


## Name of the other side: arm_l <-> arm_r, leftArm <-> rightArm, 왼팔 <-> 오른팔, leg_1 <-> leg_2.
## "" when the name says no side.
static func mirror_name(n: String) -> String:
	for rule in _SIDE_RULES:
		var re := RegEx.create_from_string(rule[0])
		var ms := re.search_all(n)
		if ms.is_empty():
			continue
		var out := ""
		var at := 0
		for m in ms:
			out += n.substr(at, m.get_start() - at) + str(rule[1][m.get_string()])
			at = m.get_end()
		return out + n.substr(at)
	return ""


## The bone and everything under it, parents first.
static func subtree(rig: Dictionary, top: String) -> Array:
	var out: Array = []
	for b in rig["bones"]:
		if is_descendant(rig, b["name"], top):
			out.append(b["name"])
	return out


## Where the mirror line is (a vertical line x = this, in character space).
## axis "center" = the character's middle (X = 0); "parent" = through the parent bone's start.
static func mirror_axis_x(rig: Dictionary, top: String, axis: String) -> float:
	if axis == "parent":
		var p: String = Chuckchu.find_bone(rig, top).get("parent", "")
		if p != "":
			return Chuckchu.compute_globals(rig)[p].origin.x
	return 0.0


static func _mirror_xf(ax: float) -> Transform2D:
	return Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2(2.0 * ax, 0))


## Mirror the bone's own Y too, so a mirrored bone is a normal (unflipped) bone pointing the other way.
const _FLIP_Y := Transform2D(Vector2(1, 0), Vector2(0, -1), Vector2.ZERO)


static func _clean(v: float, step: float) -> float:
	return snappedf(v, step) + 0.0  # + 0.0 turns -0 into 0


static func _canon_deg(d: float) -> float:
	d = _clean(wrapf(d, -180.0, 180.0), 0.001)
	return 180.0 if d <= -180.0 + 0.0005 else d


## Writes a bone transform into d with tidy numbers. near_rot: keep rot within 180 of it (NAN = -180..180).
static func _set_bone_xf(d: Dictionary, xf: Transform2D, near_rot: float = NAN) -> void:
	Chuckchu.xf_to_dict(xf, d)
	d["x"] = _clean(d["x"], 0.001)
	d["y"] = _clean(d["y"], 0.001)
	d["sx"] = _clean(d["sx"], 0.0001)
	d["sy"] = _clean(d["sy"], 0.0001)
	if is_nan(near_rot):
		d["rot"] = _canon_deg(d["rot"])
	else:
		d["rot"] = _clean(near_rot + wrapf(float(d["rot"]) - near_rot, -180.0, 180.0), 0.001)


## Sprite in a mirrored bone: same spot, image flipped left-right (sx negated).
## (flip-Y · T·R·S = T(x,-y)·R(180-rot)·S(-sx,sy))
static func _mirror_sprite(a: Dictionary) -> Dictionary:
	var m: Dictionary = a.duplicate(true)
	m["y"] = _clean(-float(a["y"]), 0.001)
	m["rot"] = _canon_deg(180.0 - float(a["rot"]))
	m["sx"] = _clean(-float(a["sx"]), 0.0001)
	return m


static func _mirror_attachment(a: Dictionary, mx: Transform2D, bone_map: Dictionary) -> Dictionary:
	if a["type"] != "mesh":
		return _mirror_sprite(a)
	var m: Dictionary = a.duplicate(true)
	var vs: Array = m["verts"]
	for i in range(0, vs.size() - 1, 2):
		var p := mx * Vector2(float(vs[i]), float(vs[i + 1]))
		vs[i] = _clean(p.x, 0.001)
		vs[i + 1] = _clean(p.y, 0.001)
	var tr: Array = m["tris"]
	for i in range(0, tr.size() - 2, 3):  # mirrored -> reverse the winding
		var t = tr[i + 1]
		tr[i + 1] = tr[i + 2]
		tr[i + 2] = t
	for wl in m["weights"]:
		for p in wl:
			p[0] = bone_map.get(p[0], p[0])
	if m.has("from_sprite"):
		m["from_sprite"] = _mirror_sprite(m["from_sprite"])
	return m


## Copy names for `names` (the part being copied): {src: dst} plus the clashing names in `clash`.
## An other-side name that already exists clashes: overwrite = reuse it (unless protect(name)), else
## a new name (arm_r_2). A name inside the part itself is never reused (arm_1 -> arm_1_mirror).
static func _plan_names(names: Array, existing: Array, overwrite: bool, protect: Callable, clash: Array) -> Dictionary:
	var src_set := {}
	for n in names:
		src_set[n] = true
	var taken := existing.duplicate()
	var used := {}
	var out := {}
	for n in names:
		var want := mirror_name(n)
		if want == "" or src_set.has(want):
			want = n + "_mirror"
		var dst := want
		if want in existing:
			clash.append(want)
			if not overwrite or used.has(want) or protect.call(want):
				dst = unique_name(taken, want)
		elif want in taken:
			dst = unique_name(taken, want)
		taken.append(dst)
		used[dst] = true
		out[n] = dst
	return out


## Names 좌우 대칭 복사 would use: {"bones": {src: dst}, "slots": {src: dst}, "clash": [existing names]}.
## Bones above the copied part are never overwritten.
static func mirror_plan(rig: Dictionary, top: String, overwrite: bool = false) -> Dictionary:
	var src := subtree(rig, top)
	var clash: Array = []
	var bones := _plan_names(src, bone_names(rig), overwrite, func(x: String) -> bool: return is_descendant(rig, top, x), clash)
	var snames: Array = []
	for s in rig["slots"]:
		if s["bone"] in src:
			snames.append(s["name"])
	var sclash: Array = []
	var slots := _plan_names(snames, slot_names(rig), overwrite, func(_x: String) -> bool: return false, sclash)
	for c in sclash:
		clash.append("이미지 " + c)
	return {"bones": bones, "slots": slots, "clash": clash}


## 좌우 대칭 복사: a mirrored copy of `top`, its child bones and their images, next to the original
## (same parent). Bones keep normal scale (the mirror is in their angle and position); sprites
## get sx negated; mesh points are mirrored. overwrite: other-side bones / images that already
## exist are replaced in place (their animation keys stay). Returns the plan with final names.
static func mirror_copy(rig: Dictionary, top: String, axis: String = "center", overwrite: bool = false) -> Dictionary:
	if Chuckchu.find_bone(rig, top).is_empty():
		return {}
	var plan := mirror_plan(rig, top, overwrite)
	var bmap: Dictionary = plan["bones"]
	var smap: Dictionary = plan["slots"]
	var mx := _mirror_xf(mirror_axis_x(rig, top, axis))
	var g := Chuckchu.compute_globals(rig)
	var new_g := {}
	for n in subtree(rig, top):
		var b := Chuckchu.find_bone(rig, n)
		var parent: String = b["parent"] if n == top else bmap[b["parent"]]
		var pg: Transform2D = g.get(parent, Transform2D.IDENTITY) if n == top else new_g[parent]
		var want: Transform2D = mx * g[n] * _FLIP_Y
		new_g[bmap[n]] = want
		var dst := Chuckchu.find_bone(rig, bmap[n])
		if dst.is_empty():
			dst = Chuckchu.new_bone(bmap[n], parent)
			for k in ["color", "jiggle"]:
				if b.has(k):
					dst[k] = b[k].duplicate() if b[k] is Dictionary else b[k]
			rig["bones"].append(dst)
		dst["parent"] = parent
		dst["length"] = b["length"]
		_set_bone_xf(dst, pg.affine_inverse() * want)
	rig["bones"] = Chuckchu.sort_bones(rig["bones"])
	for sn in smap:
		var s := Chuckchu.find_slot(rig, sn)
		var atts := {}
		for an in s["attachments"]:
			atts[an] = _mirror_attachment(s["attachments"][an], mx, bmap)
		var dst := Chuckchu.find_slot(rig, smap[sn])
		if dst.is_empty():
			dst = Chuckchu.new_slot(smap[sn], bmap[s["bone"]])
			if s.has("color"):
				dst["color"] = s["color"]
			rig["slots"].insert(Chuckchu.slot_index(rig, sn) + 1, dst)  # drawn just in front of the original
		dst["bone"] = bmap[s["bone"]]
		dst["attachments"] = atts
		dst["attachment"] = s["attachment"]
	return plan


## Other-side bones that exist for `top` and its children: {src: dst} (none inside the part itself).
static func opposite_bones(rig: Dictionary, top: String) -> Dictionary:
	var src := subtree(rig, top)
	var out := {}
	for n in src:
		var o := mirror_name(n)
		if o != "" and not o in src and not Chuckchu.find_bone(rig, o).is_empty() and not is_descendant(rig, top, o):
			out[n] = o
	return out


## 반대쪽에 셋업 값 맞추기: puts each existing other-side bone (arm_r for arm_l, ...) at the mirrored
## setup position and angle. Images, parents and animations are left alone. Returns bones changed.
static func match_opposite(rig: Dictionary, top: String, axis: String = "center") -> Array:
	var pairs := opposite_bones(rig, top)
	var mx := _mirror_xf(mirror_axis_x(rig, top, axis))
	var g := Chuckchu.compute_globals(rig)
	var done: Array = []
	for n in subtree(rig, top):
		if not pairs.has(n):
			continue
		var dst := Chuckchu.find_bone(rig, pairs[n])
		var now := Chuckchu.compute_globals(rig)
		var pg: Transform2D = now.get(dst["parent"], Transform2D.IDENTITY)
		_set_bone_xf(dst, pg.affine_inverse() * (mx * g[n] * _FLIP_Y), float(dst["rot"]))
		dst["length"] = Chuckchu.find_bone(rig, n)["length"]
		done.append(pairs[n])
	return done
