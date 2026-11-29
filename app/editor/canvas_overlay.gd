## Canvas gizmos (bones, selection, mesh, weights, grid) and mouse tools. Lives inside the canvas SubViewport.
extends Node2D

const Chuckchu = preload("res://core/chuckchu.gd")
const RigEdit = preload("res://editor/rig_edit.gd")
const MeshTools = preload("res://editor/mesh_tools.gd")
const Ui = preload("res://editor/ui_theme.gd")

enum Tool { ROTATE, MOVE, SCALE, BONE, IK, WEIGHT }

var main
var drag: Dictionary = {}
var panning := false
var mouse_world := Vector2.ZERO


func _ready() -> void:
	get_viewport().size_changed.connect(queue_redraw)


func _process(_d: float) -> void:
	# keep the grid in sync while the camera pans or zooms
	var xf := get_viewport().get_canvas_transform()
	if xf != _last_xf:
		_last_xf = xf
		queue_redraw()


var _last_xf := Transform2D()


func _to_world(screen: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen


# ================================================================ input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var wp := _to_world(mb.position)
		mouse_world = wp
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			main.zoom_step(wp, 1)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			main.zoom_step(wp, -1)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
			panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				main.release_ui_focus()
				_press(wp, mb.shift_pressed)
			else:
				_release(wp)
		get_viewport().set_input_as_handled()
		queue_redraw()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		mouse_world = _to_world(mm.position)
		if panning:
			main.camera.position -= mm.relative / main.camera.zoom.x
		elif drag.get("kind", "") == "light":
			main.lighting.set_light_pos(mouse_world)
		elif not drag.is_empty():
			_drag_move(mouse_world, mm.shift_pressed)
		elif main.lighting.active() and main.lighting.follow:
			main.lighting.set_light_pos(mouse_world)
		queue_redraw()


## The light gizmo: always in 빛 mode, elsewhere only when 빛 아이콘 is on (격자 right-click).
func light_icon_shown() -> bool:
	return main.lighting.active() and (main.show_light_icon or main.mode == "light")


func _light_hit(wp: Vector2) -> bool:
	return light_icon_shown() and wp.distance_to(main.lighting.light_pos()) * main.camera.zoom.x < 14.0


func _press(wp: Vector2, shift: bool) -> void:
	var tool: int = main.tool
	if _light_hit(wp) and not main.lighting.follow:
		drag = {"kind": "light"}
		return
	if main.mode == "light":  # light mode: clicking only selects parts
		var lh := _hit_test(wp)
		if lh.is_empty():
			main.select("", "")
		else:
			main.select(lh["type"], lh["name"])
		drag = {}
		return
	if tool == Tool.BONE and main.mode == "setup":
		var hit := _hit_bone(wp)
		drag = {"kind": "newbone", "from": wp.round(), "to": wp.round(), "hit": hit}
		return
	if tool == Tool.WEIGHT and main.mode == "setup":
		var a: Dictionary = main.active_attachment(main.selected_slot())
		if a.get("type", "") == "mesh":
			drag = {"kind": "paint", "moved": true}
			main.paint_at(wp, shift)
			return
	var hit := _hit_test(wp)
	if not hit.is_empty():
		main.select(hit["type"], hit["name"])
	if main.sel_type == "" or (main.mode == "setup" and main.is_locked(main.sel_type, main.sel_name)):
		drag = {"kind": "none", "moved": false}
		return
	_begin_drag(wp, hit.is_empty())


func _begin_drag(wp: Vector2, empty_click: bool) -> void:
	var tool: int = main.tool
	var kind := "rotate"
	match tool:
		Tool.MOVE:
			kind = "move"
		Tool.SCALE:
			kind = "scale"
		Tool.IK:
			kind = "ik"
		Tool.WEIGHT:
			kind = "rotate"
	drag = {"kind": kind, "start": wp, "moved": false, "empty": empty_click,
		"type": main.sel_type, "name": main.sel_name, "acc": 0.0, "last_angle": 0.0}
	if main.sel_type == "bone":
		var p: Dictionary = main.pose["bones"][main.sel_name]
		drag["vals"] = p.duplicate()
		var g: Transform2D = main.pose_g[main.sel_name]
		drag["origin"] = g.origin
		drag["axis_rot"] = g.get_rotation()
		var parent: String = Chuckchu.find_bone(main.rig, main.sel_name)["parent"]
		drag["parent_g"] = main.pose_g[parent] if parent != "" else Transform2D.IDENTITY
	else:
		if main.mode != "setup":
			drag = {"kind": "none", "moved": false}
			return
		var s: Dictionary = main.selected_slot()
		var a: Dictionary = s["attachments"].get(s["attachment"], {})
		if a.is_empty():
			drag = {"kind": "none", "moved": false}
			return
		drag["att"] = a.duplicate(true)
		var bg: Transform2D = main.rest_g.get(s["bone"], Transform2D.IDENTITY)
		drag["parent_g"] = bg
		drag["axis_rot"] = 0.0
		if a["type"] == "sprite":
			drag["origin"] = (bg * Chuckchu.local_xf(a)).origin
			drag["axis_rot"] = (bg * Chuckchu.local_xf(a)).get_rotation()
		else:
			var c := Vector2.ZERO
			var n := int(a["verts"].size() / 2.0)
			for i in n:
				c += Vector2(a["verts"][i * 2], a["verts"][i * 2 + 1])
			drag["origin"] = c / maxf(1.0, n)
	drag["last_angle"] = (wp - drag["origin"]).angle()


func _drag_move(wp: Vector2, shift: bool) -> void:
	var kind: String = drag.get("kind", "")
	if kind == "newbone":
		drag["to"] = wp.round()
		return
	if kind == "paint":
		main.paint_at(wp, shift)
		return
	if kind == "none" or kind == "":
		return
	if not drag["moved"] and wp.distance_to(drag["start"]) * main.camera.zoom.x < 2.0:
		return
	drag["moved"] = true
	var origin: Vector2 = drag["origin"]
	var pg: Transform2D = drag["parent_g"]
	var flip := -1.0 if pg.determinant() < 0.0 else 1.0
	if drag["type"] == "bone":
		var v: Dictionary = drag["vals"]
		match kind:
			"rotate":
				var ang := (wp - origin).angle()
				drag["acc"] += wrapf(ang - drag["last_angle"], -PI, PI)
				drag["last_angle"] = ang
				var r: float = float(v["rot"]) + rad_to_deg(drag["acc"]) * flip
				if shift:
					r = snappedf(r, 15.0)
				main.set_bone_values(drag["name"], {"rot": snappedf(r, 0.01)})
			"move":
				var d := pg.basis_xform_inv(wp - drag["start"])
				var nx: float = float(v["x"]) + d.x
				var ny: float = float(v["y"]) + d.y
				if main.pixel_snap != shift:
					nx = round(nx)
					ny = round(ny)
				else:
					nx = snappedf(nx, 0.01)
					ny = snappedf(ny, 0.01)
				main.set_bone_values(drag["name"], {"x": nx, "y": ny})
			"scale":
				if Input.is_key_pressed(KEY_CTRL):  # one axis: along the bone (X) or across it (Y)
					var fa := _axis_factor(wp, origin)
					if fa.x != 1.0:
						main.set_bone_values(drag["name"], {"sx": snappedf(float(v["sx"]) * fa.x, 0.01)})
					elif fa.y != 1.0:
						main.set_bone_values(drag["name"], {"sy": snappedf(float(v["sy"]) * fa.y, 0.01)})
				else:
					var r0 := maxf(0.5, (drag["start"] - origin).length())
					var f := (wp - origin).length() / r0
					main.set_bone_values(drag["name"], {"sx": snappedf(float(v["sx"]) * f, 0.01), "sy": snappedf(float(v["sy"]) * f, 0.01)})
			"ik":
				var res: Dictionary = RigEdit.solve_ik(main.rig, main.pose["bones"], drag["name"], wp)
				for bn in res:
					main.set_bone_values(bn, {"rot": snappedf(res[bn], 0.01)})
	else:
		var a0: Dictionary = drag["att"]
		var s: Dictionary = main.selected_slot()
		var a: Dictionary = s["attachments"][s["attachment"]]
		var delta := Transform2D.IDENTITY
		match kind:
			"rotate", "ik":
				var ang := (wp - origin).angle()
				drag["acc"] += wrapf(ang - drag["last_angle"], -PI, PI)
				drag["last_angle"] = ang
				var r: float = drag["acc"]
				if shift:
					r = snappedf(r, deg_to_rad(15.0))
				delta = Transform2D(0.0, origin) * Transform2D(r, Vector2.ZERO) * Transform2D(0.0, -origin)
			"move":
				var d: Vector2 = wp - drag["start"]
				if main.pixel_snap != shift:
					d = d.round()
				delta = Transform2D(0.0, d)
			"scale":
				var fs := Vector2.ONE
				if Input.is_key_pressed(KEY_CTRL):  # one axis of the picture
					fs = _axis_factor(wp, origin)
				else:
					var r0 := maxf(0.5, (drag["start"] - origin).length())
					var f := (wp - origin).length() / r0
					fs = Vector2(f, f)
				var ar: float = drag.get("axis_rot", 0.0)
				delta = Transform2D(0.0, origin) * Transform2D(ar, Vector2.ZERO) * Transform2D(0.0, fs, 0.0, Vector2.ZERO) * Transform2D(-ar, Vector2.ZERO) * Transform2D(0.0, -origin)
		if a["type"] == "sprite":
			var g0 := pg * Chuckchu.local_xf(a0)
			var nl := pg.affine_inverse() * delta * g0
			var vals := {}
			Chuckchu.xf_to_dict(nl, vals)
			if kind == "move" and main.pixel_snap != shift:
				vals["x"] = snappedf(vals["x"], 0.5)
				vals["y"] = snappedf(vals["y"], 0.5)
			elif kind == "move":
				vals["x"] = snappedf(vals["x"], 0.01)
				vals["y"] = snappedf(vals["y"], 0.01)
			main.set_attachment_values(s["name"], vals)
		else:
			var vs: Array = []
			for i in range(0, a0["verts"].size() - 1, 2):
				var p := delta * Vector2(a0["verts"][i], a0["verts"][i + 1])
				vs.append(snappedf(p.x, 0.001))
				vs.append(snappedf(p.y, 0.001))
			main.set_attachment_values(s["name"], {"verts": vs})


## Ctrl+scale: the axis (item's own X or Y) is picked from the first few pixels of the drag and
## kept; returns the factor for that axis (the other stays 1).
func _axis_factor(wp: Vector2, origin: Vector2) -> Vector2:
	var ar: float = drag.get("axis_rot", 0.0)
	var ax := Vector2.from_angle(ar)
	var ay := Vector2.from_angle(ar + PI * 0.5)
	var start: Vector2 = drag["start"]
	if not drag.has("axis"):
		if (wp - start).length() * main.camera.zoom.x < 4.0:
			return Vector2.ONE
		drag["axis"] = 0 if absf((wp - start).dot(ax)) >= absf((wp - start).dot(ay)) else 1
	var dir := ax if drag["axis"] == 0 else ay
	var c0 := (start - origin).dot(dir)
	var c1 := (wp - origin).dot(dir)
	var ref := maxf(absf(c0), 6.0) * (signf(c0) if c0 != 0.0 else 1.0)
	var f := 1.0 + (c1 - c0) / ref
	return Vector2(f, 1.0) if drag["axis"] == 0 else Vector2(1.0, f)


func _release(wp: Vector2) -> void:
	var kind: String = drag.get("kind", "")
	if kind == "light":
		main.commit()
		drag = {}
		return
	if kind == "newbone":
		var from: Vector2 = drag["from"]
		var to: Vector2 = drag["to"]
		if from.distance_to(to) >= 2.0:
			main.create_bone(from, to)
		elif not drag["hit"].is_empty():
			main.select("bone", drag["hit"]["name"])
		else:
			main.select("", "")
	elif kind == "paint":
		main.commit()
		main.refresh_panels()
	elif drag.get("moved", false):
		main.commit()
		main.inspector.rebuild()
	elif drag.get("empty", false) or kind == "none":
		if _hit_test(wp).is_empty():
			main.select("", "")
	drag = {}
	queue_redraw()


# ================================================================ hit testing

func _hit_bone(wp: Vector2, skip_locked: bool = false) -> Dictionary:
	var best := {}
	var best_d: float = 7.0 / main.camera.zoom.x
	for b in main.rig["bones"]:
		if skip_locked and main.is_locked("bone", b["name"]):
			continue
		var g: Transform2D = main.pose_g[b["name"]]
		var o := g.origin
		var tip := g * Vector2(float(b["length"]), 0.0)
		var d := _seg_dist(wp, o, tip)
		if d < best_d:
			best_d = d
			best = {"type": "bone", "name": b["name"]}
	return best


## In setup mode locked items (lock button in the outline) are skipped, so a click goes to what is under them.
func _hit_test(wp: Vector2) -> Dictionary:
	var skip_locked: bool = main.mode == "setup"
	if main.show_bones and main.mode != "light":
		var hb := _hit_bone(wp, skip_locked)
		if not hb.is_empty():
			return hb
	var slots: Array = main.rig["slots"]
	var order: Array = []
	for s in slots:
		order.append([main.pose["slots"][s["name"]]["order"], s])
	order.sort_custom(func(a, b): return a[0] > b[0])
	for e in order:
		var s: Dictionary = e[1]
		if main.is_hidden("slot", s["name"]) or (skip_locked and main.is_locked("slot", s["name"])):
			continue
		var a: Dictionary = main.active_attachment(s)
		if a.is_empty():
			continue
		if _hit_attachment(wp, s, a):
			if main.mode == "animate":
				return {"type": "bone", "name": s["bone"]}
			return {"type": "slot", "name": s["name"]}
	return {}


func _hit_attachment(wp: Vector2, s: Dictionary, a: Dictionary) -> bool:
	if a["type"] == "sprite":
		var img: Image = main.images.get(a["image"])
		if img == null:
			return false
		var g := RigEdit.sprite_global(main.rig, s, a, main.pose_g)
		var lp := g.affine_inverse() * wp + Vector2(img.get_size()) * 0.5
		var px := Vector2i(floori(lp.x), floori(lp.y))
		if px.x < 0 or px.y < 0 or px.x >= img.get_width() or px.y >= img.get_height():
			return false
		return img.get_pixelv(px).a > 0.1
	var pts := Chuckchu.skin_mesh(a, s["bone"], main.rest_g, main.pose_g)
	var tris: Array = a["tris"]
	for i in range(0, tris.size() - 2, 3):
		if Geometry2D.point_is_inside_triangle(wp, pts[tris[i]], pts[tris[i + 1]], pts[tris[i + 2]]):
			return true
	return false


func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# ================================================================ drawing

func _draw() -> void:
	if main == null or main.pose.is_empty():
		return
	var z: float = main.camera.zoom.x
	var px := 1.0 / z
	var vs := Vector2(get_viewport().size)
	var top_left := _to_world(Vector2.ZERO)
	var bottom_right := _to_world(vs)

	if main.show_grid and z >= 6.0:
		var c := Ui.c("grid")
		var cm := Ui.c("grid_major")
		for x in range(floori(top_left.x), ceili(bottom_right.x) + 1):
			draw_line(Vector2(x, top_left.y), Vector2(x, bottom_right.y), cm if x % 8 == 0 else c, -1.0)
		for y in range(floori(top_left.y), ceili(bottom_right.y) + 1):
			draw_line(Vector2(top_left.x, y), Vector2(bottom_right.x, y), cm if y % 8 == 0 else c, -1.0)
	if main.show_axis:  # X / Y lines through the origin
		var axis := Ui.c("axis")
		draw_line(Vector2(top_left.x, 0), Vector2(bottom_right.x, 0), axis, -1.0)
		draw_line(Vector2(0, top_left.y), Vector2(0, bottom_right.y), axis, -1.0)

	# selected slot outline / mesh
	var s: Dictionary = main.selected_slot()
	var a: Dictionary = main.active_attachment(s)
	if not a.is_empty():
		if a["type"] == "sprite" and main.images.has(a["image"]):
			var g := RigEdit.sprite_global(main.rig, s, a, main.pose_g)
			var sz := Vector2(main.images[a["image"]].get_size())
			var pts := PackedVector2Array()
			for c in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2(-0.5, -0.5)]:
				pts.append(g * (c * sz))
			draw_polyline(pts, Ui.c("accent"), -1.0)
		elif a["type"] == "mesh":
			_draw_mesh(s, a, px)

	if (main.show_bones or main.tool == Tool.BONE) and main.mode != "light":
		for b in main.rig["bones"]:
			_draw_bone(b, px)

	if drag.get("kind", "") == "newbone":
		draw_line(drag["from"], drag["to"], Ui.c("bone_sel"), -1.0)
		draw_circle(drag["from"], 2.0 * px, Ui.c("bone_sel"))

	if main.tool == Tool.WEIGHT and main.mode == "setup":
		draw_arc(mouse_world, main.brush_radius, 0, TAU, 48, Color(Ui.c("strong"), 0.8), -1.0)

	if light_icon_shown():
		_draw_light(px)


func _draw_bone(b: Dictionary, px: float) -> void:
	var g: Transform2D = main.pose_g[b["name"]]
	var o := g.origin
	var tip := g * Vector2(float(b["length"]), 0.0)
	var dir := tip - o
	var length := dir.length()
	var selected: bool = main.sel_type == "bone" and main.sel_name == b["name"]
	var painting: bool = main.tool == Tool.WEIGHT and main.paint_bone == b["name"]
	var col := Color(Ui.c("bone"), 0.85)
	if selected:
		col = Ui.c("bone_sel")
	elif painting:
		col = Ui.c("bone_paint")
	if length > 0.01:
		var n := dir.orthogonal().normalized() * minf(length * 0.12, 4.0 * px)
		var mid := o + dir * 0.22
		var poly := PackedVector2Array([o, mid + n, tip, mid - n])
		draw_colored_polygon(poly, Color(col, 0.16))
		poly.append(o)
		draw_polyline(poly, col, -1.0)
	draw_circle(o, 2.2 * px, col)


func _draw_mesh(s: Dictionary, a: Dictionary, px: float) -> void:
	var pts := Chuckchu.skin_mesh(a, s["bone"], main.rest_g, main.pose_g)
	var tris: Array = a["tris"]
	var wire := Color(Ui.c("bone"), 0.45)
	for i in range(0, tris.size() - 2, 3):
		var tri := PackedVector2Array([pts[tris[i]], pts[tris[i + 1]], pts[tris[i + 2]], pts[tris[i]]])
		draw_polyline(tri, wire, -1.0)
	var show_w: bool = main.tool == Tool.WEIGHT and main.mode == "setup"
	for i in pts.size():
		var c := Ui.c("bone")
		if show_w:
			var w := MeshTools.weight_of(a, i, main.paint_bone)
			c = Color(0.15, 0.25, 1.0).lerp(Color(1.0, 0.2, 0.15), w)
		draw_circle(pts[i], (2.0 if show_w else 1.2) * px, c)


## Sun-like handle at the preview light position (drag it to move the light).
func _draw_light(px: float) -> void:
	var p: Vector2 = main.lighting.light_pos()
	var col := Color(1.0, 0.82, 0.3)
	var r := 5.0 * px
	for i in 8:
		var d := Vector2.from_angle(i * TAU / 8.0)
		draw_line(p + d * r * 1.5, p + d * r * 2.3, col, -1.0)
	draw_circle(p, r, Color(col, 0.9))
	draw_arc(p, r, 0, TAU, 24, Color(0.2, 0.15, 0.05, 0.8), -1.0)
