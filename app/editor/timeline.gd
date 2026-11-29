## Dope-sheet timeline: one row per bone and slot, diamonds for keys.
extends Control

const Chuckchu = preload("res://core/chuckchu.gd")
const RigEdit = preload("res://editor/rig_edit.gd")
const Ui = preload("res://editor/ui_theme.gd")

const NAME_W := 160.0
const ROW_H := 22.0
const HEAD_H := 22.0

var main
var frame_w := 14.0
var scroll := 0
## Selected keys, like Unity's dope sheet: [{"type", "name", "frame"}, ...]. Click a key to pick it,
## Shift/Ctrl+click to add or remove, drag on empty cells for a selection box, drag keys to move
## them (Ctrl held while dragging = copy), Ctrl+C / Ctrl+V copy and paste at the playhead.
var sel_keys: Array = []  # entries may carry "prop" (a property row) -> only that track
## Bones opened into one row per property (▸ next to the name): bone name -> true.
var expanded := {}
const PROP_ORDER := ["pos", "rot", "scale", "scale_x", "scale_y"]
const PROP_NAMES := {"pos": "위치", "rot": "회전", "scale": "크기", "scale_x": "크기 X", "scale_y": "크기 Y"}
var drag: Dictionary = {}
const DRAG_START := 4.0
var _popup: PopupMenu
var _popup_ctx: Dictionary = {}


func _ready() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	_popup = PopupMenu.new()
	add_child(_popup)
	_popup.id_pressed.connect(_on_popup)


func rows() -> Array:
	var out: Array = []
	var anim: Dictionary = main.current_anim()
	if not anim.is_empty():  # Spine's "Draw Order" row: one key = the whole order on that frame
		out.append({"type": "draworder", "name": "", "depth": 0, "color": "", "prop": "", "tracks": false})
	for b in main.rig["bones"]:
		var depth := RigEdit.bone_depth(main.rig, b["name"])
		var tr: Dictionary = RigEdit.item_tracks(anim, "bone", b["name"]) if not anim.is_empty() else {}
		out.append({"type": "bone", "name": b["name"], "depth": depth, "color": b.get("color", ""), "prop": "", "tracks": not tr.is_empty()})
		if expanded.get(b["name"], false):
			for prop in PROP_ORDER:
				if tr.has(prop):
					out.append({"type": "bone", "name": b["name"], "depth": depth + 1, "color": b.get("color", ""), "prop": prop, "tracks": false})
	for s in main.rig["slots"]:
		out.append({"type": "slot", "name": s["name"], "depth": 0, "color": s.get("color", ""), "prop": "", "tracks": false})
	return out


## Frames that hold a key on this row (one property's track for a property row).
func row_frames(anim: Dictionary, r: Dictionary) -> Array:
	if r["type"] == "draworder":
		var fr := {}
		for sn in anim["slots"]:
			for k in anim["slots"][sn].get("order", []):
				fr[int(round(float(k["t"]) * main.fps()))] = true
		var l := fr.keys()
		l.sort()
		return l
	var prop: String = r.get("prop", "")
	if prop == "":
		return RigEdit.key_frames(anim, r["type"], r["name"], main.fps())
	var out: Array = []
	for k in RigEdit.item_tracks(anim, r["type"], r["name"]).get(prop, []):
		var f := int(round(float(k["t"]) * main.fps()))
		if not f in out:
			out.append(f)
	out.sort()
	return out


func _row_interp(anim: Dictionary, r: Dictionary, f: int) -> String:
	if r["type"] == "draworder":
		return "step"
	var prop: String = r.get("prop", "")
	if prop == "":
		return RigEdit.interp_at(anim, r["type"], r["name"], f / main.fps())
	for k in RigEdit.item_tracks(anim, r["type"], r["name"]).get(prop, []):
		if int(round(float(k["t"]) * main.fps())) == f:
			return k["i"]
	return "linear"


func _cell(r: Dictionary, f: int) -> Dictionary:
	return {"type": r["type"], "name": r["name"], "frame": f, "prop": r.get("prop", "")}


func _frame_at(x: float) -> int:
	return maxi(0, int(round((x - NAME_W - frame_w * 0.5) / frame_w)))


func _x_of(f: int) -> float:
	return NAME_W + frame_w * 0.5 + f * frame_w


func _row_at(y: float) -> int:
	if y < HEAD_H:
		return -1
	return int((y - HEAD_H) / ROW_H) + scroll


func _key_shape(cx: float, cy: float, d: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(cx, cy - d), Vector2(cx + d, cy), Vector2(cx, cy + d), Vector2(cx - d, cy)])


func _draw() -> void:
	var font := get_theme_default_font()
	var fs := Ui.FS
	draw_rect(Rect2(Vector2.ZERO, size), Ui.c("panel"))
	var anim: Dictionary = main.current_anim()
	if anim.is_empty():
		draw_string(font, Vector2(12, 30), "움직이기 모드(Tab)에서 타임라인을 사용합니다.", HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.FS, Ui.c("sub"))
		return
	var fps: float = main.fps()
	var n := Chuckchu.frame_count(main.rig, anim)
	var cur: int = main.frame()
	var line := Ui.c("cellline")
	# columns: alternating, past-the-end dimmed, current frame tinted
	var last_visible := int((size.x - NAME_W) / frame_w) + 1
	var label_every := 1 if frame_w >= 22 else (2 if frame_w >= 14 else (5 if frame_w >= 8 else 10))
	for f in range(0, last_visible):
		var x := _x_of(f)
		var col_rect := Rect2(x - frame_w * 0.5, HEAD_H, frame_w, size.y - HEAD_H)
		if f > n:
			draw_rect(col_rect, Ui.c("tl_out"))
		elif f % 2 == 1:
			draw_rect(col_rect, Ui.c("tl_alt"))
		if f == cur and not main.playing:
			draw_rect(col_rect, Ui.c("tl_cur"))
		draw_line(Vector2(x + frame_w * 0.5, HEAD_H), Vector2(x + frame_w * 0.5, size.y), line)
		if f % label_every == 0 and f != cur:
			draw_string(font, Vector2(x - frame_w * 0.5 + 3, 15), str(f), HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.FS, Ui.c("mute"))
	var end_x := _x_of(n) + frame_w * 0.5
	draw_line(Vector2(end_x, HEAD_H), Vector2(end_x, size.y), Ui.c("endline"), 1.0)
	# rows
	var all := rows()
	var y := HEAD_H
	for i in range(scroll, all.size()):
		if y > size.y:
			break
		var r: Dictionary = all[i]
		var selected: bool = main.sel_type == r["type"] and main.sel_name == r["name"]
		if selected:
			draw_rect(Rect2(NAME_W, y, size.x - NAME_W, ROW_H), Ui.c("tl_selrow"))
		draw_line(Vector2(NAME_W, y + ROW_H), Vector2(size.x, y + ROW_H), line)
		var moving: bool = drag.get("kind") == "keys" and drag.get("moved", false)
		var delta: int = drag.get("to", 0) - drag.get("from", 0) if moving else 0
		for f in row_frames(anim, r):
			var kc := key_color(_row_interp(anim, r, f))
			var is_sel := is_selected(r["type"], r["name"], f, r.get("prop", ""))
			var cy := y + ROW_H * 0.5
			if is_sel and moving:
				if drag.get("copy", false):  # the original stays when copying
					draw_colored_polygon(_key_shape(_x_of(f), cy, 5.0), Color(kc, 0.45))
				var cx2 := _x_of(maxi(0, f + delta))
				draw_colored_polygon(_key_shape(cx2, cy, 7.5), Ui.c("accent"))
				draw_colored_polygon(_key_shape(cx2, cy, 5.0), kc)
				continue
			var cx := _x_of(f)
			if is_sel:
				draw_colored_polygon(_key_shape(cx, cy, 7.5), Ui.c("strong"))
			draw_colored_polygon(_key_shape(cx, cy, 5.0), kc)
		y += ROW_H
	if drag.get("kind") == "box" and drag.get("moved", false):
		var br := Rect2(drag["start"], Vector2.ZERO).expand(drag["now"])
		draw_rect(br, Color(Ui.c("accent"), 0.12))
		draw_rect(br, Ui.c("accent"), false, 1.0)
	# name column (drawn over the cells so it stays put)
	draw_rect(Rect2(0, 0, NAME_W, size.y), Ui.c("panel"))
	y = HEAD_H
	for i in range(scroll, all.size()):
		if y > size.y:
			break
		var r: Dictionary = all[i]
		var selected: bool = main.sel_type == r["type"] and main.sel_name == r["name"]
		if selected:
			draw_rect(Rect2(0, y, NAME_W, ROW_H), Ui.c("sel"))
		if r["color"] != "":
			draw_rect(Rect2(0, y + 1, 4, ROW_H - 1), Color(r["color"]))
		var indent: float = 10.0 + r["depth"] * 9.0
		var col := Ui.c("sel_text") if selected else (Ui.c("bone_text") if r["type"] == "bone" else Ui.c("slot_text"))
		var icy := y + ROW_H * 0.5
		if r["type"] == "draworder":  # three stacked bars = layers
			for li in 3:
				draw_rect(Rect2(indent, icy - 4.5 + li * 3.5, 9, 2), Color(Ui.c("sub"), 0.9 - li * 0.25))
			draw_string(font, Vector2(indent + 13, y + 15), "그리기 순서", HORIZONTAL_ALIGNMENT_LEFT, NAME_W - indent - 16, fs, Ui.c("sub"))
			draw_line(Vector2(0, y + ROW_H), Vector2(NAME_W, y + ROW_H), line)
			y += ROW_H
			continue
		if r.get("prop", "") != "":
			draw_string(font, Vector2(indent + 13, y + 15), PROP_NAMES.get(r["prop"], r["prop"]), HORIZONTAL_ALIGNMENT_LEFT, NAME_W - indent - 16, fs, Ui.c("sub"))
			draw_line(Vector2(0, y + ROW_H), Vector2(NAME_W, y + ROW_H), line)
			y += ROW_H
			continue
		if r.get("tracks", false):  # ▸ / ▾: open the bone into property rows
			var ax := indent - 5.0
			var tri := PackedVector2Array([Vector2(ax - 3, icy - 3.5), Vector2(ax + 2.5, icy), Vector2(ax - 3, icy + 3.5)]) if not expanded.get(r["name"], false) \
				else PackedVector2Array([Vector2(ax - 3.5, icy - 2.5), Vector2(ax + 3.5, icy - 2.5), Vector2(ax, icy + 2.5)])
			draw_colored_polygon(tri, Color(col, 0.7))
		if r["type"] == "bone":
			var pts := _key_shape(indent + 4, icy, 3.6)
			pts.append(pts[0])
			draw_polyline(pts, Color(col, 0.8), 1.2, true)
		else:
			draw_rect(Rect2(indent + 1, icy - 3.5, 7, 7), Color(col, 0.8))
		draw_string(font, Vector2(indent + 13, y + 15), r["name"], HORIZONTAL_ALIGNMENT_LEFT, NAME_W - indent - 16, fs, col)
		draw_line(Vector2(0, y + ROW_H), Vector2(NAME_W, y + ROW_H), line)
		y += ROW_H
	# ruler
	draw_rect(Rect2(0, 0, NAME_W, HEAD_H), Ui.c("panel"))
	draw_string(font, Vector2(10, 15), "우클릭 메뉴 · Z/X 앞뒤", HORIZONTAL_ALIGNMENT_LEFT, NAME_W - 14, Ui.FS, Ui.c("mute"))
	draw_line(Vector2(NAME_W, 0), Vector2(NAME_W, size.y), Ui.c("line"))
	draw_line(Vector2(0, HEAD_H), Vector2(size.x, HEAD_H), Ui.c("line"))
	# playhead with a frame-number tag
	var px := _x_of(cur)
	if main.playing:
		px = NAME_W + frame_w * 0.5 + main.time * fps * frame_w
	if px >= NAME_W:
		var tag := str(cur)
		var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.FS).x + 8
		draw_rect(Rect2(px - tw * 0.5, 3, tw, 16), Ui.c("playhead"))
		draw_string(font, Vector2(px - tw * 0.5 + 4, 15), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.FS, Ui.c("on_playhead"))
		draw_line(Vector2(px, HEAD_H - 3), Vector2(px, size.y), Ui.c("playhead"), 1.5)
	draw_legend(font)


static func key_color(interp: String) -> Color:
	match interp:
		"step":
			return Ui.c("key_step")
		"ease":
			return Ui.c("key_ease")
		"curve":
			return Ui.c("key_curve")
	return Ui.c("key")


func draw_legend(font: Font) -> void:
	var x := size.x - 334
	var y := size.y - 7
	if x < NAME_W + 40:
		return
	draw_rect(Rect2(x - 12, y - 14, 346, 20), Color(Ui.c("panel"), 0.92))
	for e in [["직선", Ui.c("key")], ["부드럽게", Ui.c("key_ease")], ["곡선", Ui.c("key_curve")], ["계단", Ui.c("key_step")]]:
		draw_colored_polygon(_key_shape(x, y - 4, 4.0), e[1])
		draw_string(font, Vector2(x + 8, y), e[0], HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.FS, Ui.c("sub"))
		x += 84


func is_selected(type: String, name: String, f: int, prop: String = "") -> bool:
	for k in sel_keys:
		if k["frame"] == f and k["name"] == name and k["type"] == type and k.get("prop", "") == prop:
			return true
	return false


func clear_selection() -> void:
	sel_keys.clear()
	queue_redraw()


func _toggle(row: Dictionary, f: int) -> void:
	var cell := _cell(row, f)
	for i in sel_keys.size():
		if is_selected_in([sel_keys[i]], cell):
			sel_keys.remove_at(i)
			return
	sel_keys.append(cell)


## Keys inside a rectangle of the cell area.
func _keys_in(rect: Rect2) -> Array:
	var out: Array = []
	var anim: Dictionary = main.current_anim()
	var all := rows()
	var fps: float = main.fps()
	for i in range(scroll, all.size()):
		var cy := HEAD_H + (i - scroll) * ROW_H + ROW_H * 0.5
		if cy < rect.position.y - 4 or cy > rect.end.y + 4:
			continue
		var r: Dictionary = all[i]
		for f in row_frames(anim, r):
			var cx := _x_of(f)
			if cx >= rect.position.x - 4 and cx <= rect.end.x + 4:
				out.append(_cell(r, f))
	return out


func _gui_input(event: InputEvent) -> void:
	var anim: Dictionary = main.current_anim()
	if anim.is_empty():
		return
	var all := rows()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var up := mb.button_index == MOUSE_BUTTON_WHEEL_UP
			if mb.ctrl_pressed:
				frame_w = clampf(frame_w + (2.0 if up else -2.0), 6.0, 40.0)
			else:
				scroll = clampi(scroll + (-1 if up else 1), 0, maxi(0, all.size() - 1))
			queue_redraw()
			accept_event()
			return
		var ri := _row_at(mb.position.y)
		var row: Dictionary = all[ri] if ri >= 0 and ri < all.size() else {}
		var f := _frame_at(mb.position.x)
		var on_key := false
		if not row.is_empty() and mb.position.x > NAME_W:
			on_key = f in row_frames(anim, row)
		var add := mb.shift_pressed or mb.ctrl_pressed
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			main.release_ui_focus()  # a number box left focused would swallow Delete / Ctrl+C
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if mb.position.x < NAME_W:
				if not row.is_empty():
					var indent: float = 10.0 + row["depth"] * 9.0
					if row.get("tracks", false) and mb.position.x < indent + 2.0:
						expanded[row["name"]] = not expanded.get(row["name"], false)
						queue_redraw()
						return
					if row["type"] == "draworder":
						main._set_left_tab("order")  # show the order list
						return
					main.select(row["type"], row["name"])
				return
			if mb.position.y < HEAD_H:  # ruler: scrub
				drag = {"kind": "scrub"}
				main.set_frame(f)
			elif on_key:
				var was: bool = is_selected(row["type"], row["name"], f, row.get("prop", ""))
				if not was:
					if not add:
						sel_keys.clear()
					sel_keys.append(_cell(row, f))
				drag = {"kind": "keys", "from": f, "to": f, "start": mb.position, "moved": false,
					"row": row, "frame": f, "toggle_off": was and add}
				if row["type"] != "draworder" and (main.sel_type != row["type"] or main.sel_name != row["name"]):
					var keep := sel_keys.duplicate()
					main.select(row["type"], row["name"])
					sel_keys = keep
				main.set_frame(f)
			else:
				if not add:
					sel_keys.clear()
				drag = {"kind": "box", "start": mb.position, "now": mb.position, "moved": false, "frame": f, "base": sel_keys.duplicate()}
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			match drag.get("kind", ""):
				"keys":
					if drag["moved"]:  # the release spot counts too
						var lo := 1 << 30
						for k in sel_keys:
							lo = mini(lo, k["frame"])
						drag["to"] = maxi(f, drag["from"] - lo)
					var delta: int = drag["to"] - drag["from"]
					if drag["moved"] and delta != 0:
						sel_keys = main.timeline_move_selection(sel_keys, delta, mb.ctrl_pressed or drag.get("copy", false))
						main.set_frame(maxi(0, drag["to"]))
					elif not drag["moved"] and drag["toggle_off"]:
						_toggle(drag["row"], drag["frame"])
				"box":
					if drag["moved"]:
						_box_to(mb.position)
					else:
						main.set_frame(drag["frame"])
			drag = {}
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if on_key and not is_selected(row["type"], row["name"], f, row.get("prop", "")):
				sel_keys = [_cell(row, f)]
				queue_redraw()
			_open_menu(row, f, on_key, mb.global_position)
	elif event is InputEventMouseMotion and not drag.is_empty():
		var mm := event as InputEventMouseMotion
		var f := _frame_at(mm.position.x)
		match drag["kind"]:
			"scrub":
				main.set_frame(f)
			"keys":
				if mm.position.distance_to(drag["start"]) > DRAG_START:
					drag["moved"] = true
				# keys can't go before frame 0
				var lo := 1 << 30
				for k in sel_keys:
					lo = mini(lo, k["frame"])
				drag["to"] = maxi(f, drag["from"] - lo)
				drag["copy"] = mm.ctrl_pressed
			"box":
				if mm.position.distance_to(drag["start"]) > DRAG_START:
					drag["moved"] = true
					_box_to(mm.position)
		queue_redraw()


func _box_to(pos: Vector2) -> void:
	drag["now"] = pos
	var r := Rect2(drag["start"], Vector2.ZERO).expand(pos)
	var picked: Array = drag["base"].duplicate()
	for k in _keys_in(r):
		if not is_selected_in(picked, k):
			picked.append(k)
	sel_keys = picked


static func is_selected_in(list: Array, k: Dictionary) -> bool:
	for x in list:
		if x["frame"] == k["frame"] and x["name"] == k["name"] and x["type"] == k["type"] and x.get("prop", "") == k.get("prop", ""):
			return true
	return false


func _open_menu(row: Dictionary, f: int, on_key: bool, at: Vector2) -> void:
	_popup.clear()
	_popup_ctx = {"row": row, "frame": f}
	if not row.is_empty() and on_key and row["type"] == "draworder":
		_popup.add_item("이 순서 키 삭제", 3)
	elif not row.is_empty() and on_key:
		var many := "선택한 키 %d개 " % sel_keys.size() if sel_keys.size() > 1 else ""
		_popup.add_item(many + "보간: 직선", 0)
		_popup.add_item(many + "보간: 부드럽게 (천천히 시작·멈춤)", 1)
		_popup.add_item(many + "보간: 천천히 시작", 11)
		_popup.add_item(many + "보간: 천천히 멈춤", 12)
		_popup.add_item(many + "보간: 튕기듯 멈춤", 13)
		_popup.add_item(many + "보간: 계단", 2)
		_popup.add_separator()
		_popup.add_item("이 키 삭제", 3)
	elif not row.is_empty() and row["type"] == "draworder":
		_popup.add_item("현재 순서로 키 추가", 14)
	elif not row.is_empty():
		_popup.add_item("현재 값으로 키 추가", 4)
	if not sel_keys.is_empty():
		_popup.add_separator()
		_popup.add_item("선택한 키 %d개 복사" % sel_keys.size(), 8)
		_popup.set_item_shortcut(_popup.item_count - 1, _sc(KEY_C), true)
		_popup.add_item("선택한 키 %d개 삭제" % sel_keys.size(), 9)
		_popup.set_item_shortcut(_popup.item_count - 1, _sc(KEY_DELETE, false), true)
	if not main.key_clip.is_empty():
		_popup.add_item("붙여넣기 (프레임 %d부터)" % f, 10)
		_popup.set_item_shortcut(_popup.item_count - 1, _sc(KEY_V), true)
	_popup.add_separator()
	_popup.add_item("프레임 %d 전체 복사" % f, 5)
	_popup.add_item("프레임 %d에 붙여넣기" % f, 6)
	_popup.add_item("프레임 %d 키 전부 삭제" % f, 7)
	_popup.position = Vector2i(at)
	_popup.reset_size()
	_popup.popup()


func _on_popup(id: int) -> void:
	var row: Dictionary = _popup_ctx.get("row", {})
	var f: int = _popup_ctx.get("frame", 0)
	match id:
		0:
			main.keys_set_interp(sel_keys, "linear")
		1:
			main.keys_set_interp(sel_keys, "ease")
		2:
			main.keys_set_interp(sel_keys, "step")
		11:
			main.keys_set_interp(sel_keys, "curve", main.CURVE_PRESETS["ease_in"])
		12:
			main.keys_set_interp(sel_keys, "curve", main.CURVE_PRESETS["ease_out"])
		13:
			main.keys_set_interp(sel_keys, "curve", main.CURVE_PRESETS["back"])
		3:
			main.timeline_delete_keys(row, f)
			sel_keys.clear()
		4:
			main.timeline_insert_key(row, f)
		5:
			main.copy_frame(f)
		6:
			main.paste_frame(f)
		7:
			main.delete_frame(f)
			sel_keys.clear()
		8:
			main.copy_keys(sel_keys)
		9:
			main.delete_keys_sel(sel_keys)
			sel_keys.clear()
		10:
			sel_keys = main.paste_keys(f)
		14:
			main.key_draw_order_here(f)
	queue_redraw()


func _sc(key: Key, ctrl := true) -> Shortcut:
	var sc := Shortcut.new()
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.ctrl_pressed = ctrl
	sc.events = [ev]
	return sc
