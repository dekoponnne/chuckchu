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
