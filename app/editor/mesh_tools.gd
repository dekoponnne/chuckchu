## Mesh helpers: grid mesh from an image's opaque area, automatic weights, weight brush.
extends RefCounted

const Chuckchu = preload("res://core/chuckchu.gd")


static func _cell_has_alpha(img: Image, x0: int, y0: int, cell: int) -> bool:
	for y in range(y0, mini(y0 + cell, img.get_height())):
		for x in range(x0, mini(x0 + cell, img.get_width())):
			if img.get_pixel(x, y).a > 0.05:
				return true
	return false


## Builds a mesh attachment covering the opaque cells of img.
## sprite_global: the sprite's global transform (image is centered on it).
static func grid_mesh(img: Image, image_name: String, cell: int, sprite_global: Transform2D) -> Dictionary:
	cell = maxi(1, cell)
	var w := img.get_width()
	var h := img.get_height()
	var cols := ceili(float(w) / cell)
	var rows := ceili(float(h) / cell)
	var index := {}
	var verts: Array = []
	var uvs: Array = []
	var tris: Array = []
	var half := Vector2(w, h) * 0.5
	for cy in rows:
		for cx in cols:
			if not _cell_has_alpha(img, cx * cell, cy * cell, cell):
				continue
			var corners := [Vector2i(cx, cy), Vector2i(cx + 1, cy), Vector2i(cx + 1, cy + 1), Vector2i(cx, cy + 1)]
			var ids: Array = []
			for c in corners:
				if not index.has(c):
					var px := Vector2(mini(c.x * cell, w), mini(c.y * cell, h))
					index[c] = int(verts.size() / 2.0)
					var gp := sprite_global * (px - half)
					verts.append(snappedf(gp.x, 0.001))
					verts.append(snappedf(gp.y, 0.001))
					uvs.append(px.x)
					uvs.append(px.y)
				ids.append(index[c])
			tris.append_array([ids[0], ids[1], ids[2], ids[0], ids[2], ids[3]])
	return {"type": "mesh", "image": image_name, "verts": verts, "uvs": uvs, "tris": tris,
		"weights": [], "grid": cell}


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Default bones for auto weights: the slot's bone, its parent and all its descendants.
static func default_weight_bones(rig: Dictionary, slot_bone: String) -> Array:
	var b := Chuckchu.find_bone(rig, slot_bone)
	if b.is_empty():
		return []
	var subtree: Array = [slot_bone]
	for x in rig["bones"]:  # bones are ordered parents-first
		if x["parent"] in subtree:
			subtree.append(x["name"])
	if b["parent"] != "":
		subtree.push_front(b["parent"])
	return subtree


## Distance-based weights (setup pose). bones: names allowed to influence.
static func auto_weights(rig: Dictionary, att: Dictionary, bones: Array, slot_bone: String) -> void:
	var g := Chuckchu.compute_globals(rig)
	var segs: Array = []
	for bn in bones:
		var b := Chuckchu.find_bone(rig, bn)
		if b.is_empty():
			continue
		var bg: Transform2D = g[bn]
		segs.append([bn, bg.origin, bg * Vector2(float(b["length"]), 0.0)])
	var names := {}
	for b in rig["bones"]:
		names[b["name"]] = true
	var verts: Array = att["verts"]
	var weights: Array = []
	for i in int(verts.size() / 2.0):
		var v := Vector2(verts[i * 2], verts[i * 2 + 1])
		var pairs: Array = []
		for s in segs:
			var d := _seg_dist(v, s[1], s[2])
			pairs.append([s[0], 1.0 / pow(d + 1.0, 4.0)])
		pairs.sort_custom(func(a, b): return a[1] > b[1])
		if pairs.size() > Chuckchu.MAX_INFLUENCES:
			pairs.resize(Chuckchu.MAX_INFLUENCES)
		var total := 0.0
		for p in pairs:
			total += p[1]
		var keep: Array = []
		for p in pairs:
			if total > 0.0 and p[1] / total >= 0.02:
				keep.append(p)
		weights.append(Chuckchu.normalize_weights(keep, slot_bone, names))
	att["weights"] = weights


## Adds (amount > 0) or removes weight for one bone around a point (skeleton space, setup pose).
static func paint(rig: Dictionary, att: Dictionary, bone: String, center: Vector2, radius: float, amount: float, slot_bone: String) -> bool:
	var names := {}
	for b in rig["bones"]:
		names[b["name"]] = true
	if not names.has(bone):
		return false
	var verts: Array = att["verts"]
	var changed := false
	for i in int(verts.size() / 2.0):
		var v := Vector2(verts[i * 2], verts[i * 2 + 1])
		var d := v.distance_to(center)
		if d > radius:
			continue
		var f := amount * (1.0 - d / radius)
		var wl: Dictionary = {}
		for p in att["weights"][i]:
			wl[p[0]] = float(p[1])
		var cur: float = wl.get(bone, 0.0)
		var nw := clampf(cur + f, 0.0, 1.0)
		var others := 0.0
		for k in wl:
			if k != bone:
				others += wl[k]
		if others <= 0.0001:
			if f < 0.0:
				continue  # only this bone: nothing to hand the weight to
			wl = {bone: 1.0}
		else:
			var scale := (1.0 - nw) / others
			for k in wl.keys():
				if k != bone:
					wl[k] = wl[k] * scale
			wl[bone] = nw
		var pairs: Array = []
		for k in wl:
			pairs.append([k, wl[k]])
		att["weights"][i] = Chuckchu.normalize_weights(pairs, slot_bone, names)
		changed = true
	return changed


static func weight_of(att: Dictionary, vi: int, bone: String) -> float:
	if vi >= att["weights"].size():
		return 0.0
	for p in att["weights"][vi]:
		if p[0] == bone:
			return float(p[1])
	return 0.0
