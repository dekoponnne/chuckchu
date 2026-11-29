## Dialog: pick which Aseprite layers (and which frame) to import as parts.
extends ConfirmationDialog

const Ase = preload("res://editor/aseprite.gd")
const Ui = preload("res://editor/ui_theme.gd")

signal picked(items: Array)  # [[layer name, Image], ...] in back-to-front order

var doc: Dictionary
var source_path := ""
var frame := 0
var rows: Array = []  # {"layer": Dictionary, "check": CheckBox, "thumb": TextureRect}
var r_map_rows: Array = []  # layer indices that are normal/mask maps of another layer
## Layers dragged onto another layer: layer index -> index of the layer whose part they become
## a swap image of. Unticking the swap row's box splits it back out.
var swap_of := {}
var _state := {}  # layer index -> ticked, kept while the list is rebuilt
var _hover := -1
var _hover_box: StyleBoxFlat
## Slot that slides open above the list while a swap image is dragged: drop there to split it out.
var out_zone: PanelContainer
var _zone_on := false
var _zone_box: StyleBoxFlat
var _zone_hot: StyleBoxFlat
const ZONE_H := 40.0

const MAP_SUFFIX := {"_n": "normal", "_normal": "normal", "_m": "mask", "_mask": "mask"}


## ["normal"|"mask", base layer name] when this layer is a painted map of a sibling layer, else [].
func _map_role(l: Dictionary) -> Array:
	if int(l["type"]) != Ase.TYPE_NORMAL:
		return []
	var name: String = l["name"]
	for suf in MAP_SUFFIX:
		if name.length() > suf.length() and name.to_lower().ends_with(suf):
			var base := name.substr(0, name.length() - suf.length())
			for o in doc["layers"]:
				if o["name"] == base and o["group_path"] == l["group_path"] and int(o["type"]) == Ase.TYPE_NORMAL:
					return [MAP_SUFFIX[suf], base]
	return []


func _map_of(base: Dictionary, role: String) -> Dictionary:
	for l in doc["layers"]:
		var r := _map_role(l)
		if not r.is_empty() and r[0] == role and r[1] == base["name"] and l["group_path"] == base["group_path"]:
			return l
	return {}
var _count_label: Label
var _list: VBoxContainer


func setup(document: Dictionary, file_name: String) -> void:
	doc = document
	title = "Aseprite 레이어 가져오기"
	ok_button_text = "가져오기"
	cancel_button_text = "취소"
	min_size = Vector2i(460, 560)
	get_ok_button().theme_type_variation = "DialogPrimary"
	get_cancel_button().theme_type_variation = "DialogButton"
	get_ok_button().custom_minimum_size = Vector2(110, 32)
	get_cancel_button().custom_minimum_size = Vector2(80, 32)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	var t := Label.new()
	t.text = file_name
	t.theme_type_variation = "TitleLabel"
	root.add_child(t)
	var normal_count := 0
	for l in doc["layers"]:
		if l["type"] == Ase.TYPE_NORMAL:
			normal_count += 1
	var sub := Label.new()
	sub.text = "%d × %d px  ·  레이어 %d개  ·  프레임 %d개" % [doc["width"], doc["height"], normal_count, doc["frames"].size()]
	sub.theme_type_variation = "SubLabel"
	root.add_child(sub)

	if doc["frames"].size() > 1:
		var fr := HBoxContainer.new()
		var fl := Label.new()
		fl.text = "가져올 프레임"
		fl.theme_type_variation = "SubLabel"
		fr.add_child(fl)
		var ob := OptionButton.new()
		ob.focus_mode = Control.FOCUS_NONE
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for i in doc["frames"].size():
			var tag := ""
			for tg in doc["tags"]:
				if i >= tg["from"] and i <= tg["to"]:
					tag = "  (" + tg["name"] + ")"
			ob.add_item("%d번 프레임%s" % [i + 1, tag])
		ob.item_selected.connect(func(i):
			frame = i
			_refresh_thumbs())
		fr.add_child(ob)
		root.add_child(fr)

	var tools := HBoxContainer.new()
	var all := Button.new()
	all.text = "전체 선택"
	all.theme_type_variation = "GhostButton"
	all.focus_mode = Control.FOCUS_NONE
	all.pressed.connect(func(): _set_all(true))
	tools.add_child(all)
	var none := Button.new()
	none.text = "전체 해제"
	none.theme_type_variation = "GhostButton"
	none.focus_mode = Control.FOCUS_NONE
	none.pressed.connect(func(): _set_all(false))
	tools.add_child(none)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(sp)
	_count_label = Label.new()
	_count_label.theme_type_variation = "SectionLabel"
	tools.add_child(_count_label)
	root.add_child(tools)

	_zone_box = Ui.sb(Color(Ui.c("accent"), 0.06), 3, 10, 0)
	_zone_box.border_color = Color(Ui.c("accent"), 0.6)
	_zone_box.set_border_width_all(1)
	_zone_hot = Ui.sb(Color(Ui.c("accent"), 0.2), 3, 10, 0)
	_zone_hot.border_color = Ui.c("accent")
	_zone_hot.set_border_width_all(2)
	out_zone = PanelContainer.new()
	out_zone.clip_contents = true
	out_zone.custom_minimum_size = Vector2(0, 0)
	out_zone.visible = false
	out_zone.add_theme_stylebox_override("panel", _zone_box)
	var zl := Label.new()
	zl.text = "여기에 놓으면 교체용 풀기"
	zl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	zl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	zl.add_theme_color_override("font_color", Ui.c("accent"))
	zl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	out_zone.add_child(zl)
	out_zone.set_drag_forwarding(Callable(), _can_drop_zone, _drop_out)
	root.add_child(out_zone)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Field"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)
	panel.set_drag_forwarding(Callable(), _can_drop_out, _drop_out)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(_list)
	root.add_child(scroll)

	_hover_box = Ui.sb(Color(Ui.c("accent"), 0.18), 3, 0, 0)
	_hover_box.border_color = Ui.c("accent")
	_hover_box.set_border_width_all(1)
	_rebuild_list()

	var note := Label.new()
	note.text = "레이어 하나가 파츠 하나가 돼요. 레이어를 다른 레이어 위로 끌어다 놓으면 그 파츠의 교체용 이미지로 묶여요. 풀 때는 체크를 풀거나, 끌 때 위에 생기는 칸에 놓으세요. 숨김·배경·참조 레이어는 처음에 꺼져 있고, 그룹을 체크하면 안의 레이어가 한꺼번에 선택돼요. '이름_n'(노멀맵)·'이름_m'(라이트 마스크) 레이어는 그 파츠의 맵으로 자동 연결돼요."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.theme_type_variation = "SubLabel"
	note.custom_minimum_size = Vector2(400, 0)
	root.add_child(note)

	_refresh_thumbs()
	_update_count()
	confirmed.connect(_on_confirmed)


## (Re)builds the rows. The file lists layers bottom-to-top, each group right before its children;
## show them like Aseprite does: top-to-bottom, group header above its children. Swap layers sit
## right under the layer they belong to.
func _rebuild_list() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	rows.clear()
	r_map_rows.clear()
	_hover = -1
	_add_rows(_build_tree())
	if _count_label != null:
		_refresh_thumbs()


func _process(_d: float) -> void:
	var dragging := get_viewport().gui_is_dragging()
	if _hover >= 0 and not dragging:
		_set_hover(-1)
	if _zone_on and not dragging:
		_show_zone(false)


## Slides the "drop here to split it out" slot open (or shut).
func _show_zone(on: bool) -> void:
	if on == _zone_on:
		return
	_zone_on = on
	out_zone.add_theme_stylebox_override("panel", _zone_box)
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if on:
		out_zone.visible = true
		tw.tween_property(out_zone, "custom_minimum_size:y", ZONE_H, 0.16)
	else:
		tw.tween_property(out_zone, "custom_minimum_size:y", 0.0, 0.12)
		tw.tween_callback(func():
			if not _zone_on:
				out_zone.visible = false)


func _can_drop_zone(_at: Vector2, data) -> bool:
	_set_hover(-1)
	var ok := _is_swap_drag(data)
	out_zone.add_theme_stylebox_override("panel", _zone_hot if ok else _zone_box)
	return ok


func _set_hover(idx: int) -> void:
	if idx == _hover:
		return
	_hover = idx
	for r in rows:
		r["panel"].add_theme_stylebox_override("panel", _hover_box if r["layer"]["index"] == idx else StyleBoxEmpty.new())


## A layer that can become a part (or a swap image): a normal, non-map layer.
func _is_part_layer(l: Dictionary) -> bool:
	return int(l["type"]) == Ase.TYPE_NORMAL and _map_role(l).is_empty()


func _drag(_at: Vector2, idx: int):
	var l: Dictionary = doc["layers"][idx]
	if not _is_part_layer(l):
		return null
	var lb := Label.new()
	lb.text = "  %s  " % l["name"]
	var pv := PanelContainer.new()
	pv.theme_type_variation = "Card"
	pv.add_child(lb)
	pv.modulate = Color(1, 1, 1, 0.85)
	_list.set_drag_preview(pv)
	if swap_of.has(idx):
		_show_zone(true)
	return {"ase_layer": idx}


## Where a drop on row `idx` sends the dragged layer: that row's layer, or the layer it is a swap of.
func _drop_target(data, idx: int) -> int:
	if not (data is Dictionary and data.has("ase_layer")):
		return -1
	var t: int = swap_of.get(idx, idx)
	if t == data["ase_layer"] or not _is_part_layer(doc["layers"][t]):
		return -1
	return t


## Remembers the ticks of the part rows before the list is rebuilt.
func _save_state() -> void:
	for r in rows:
		if not r["swap"]:
			_state[r["layer"]["index"]] = r["check"].button_pressed


func _is_swap_drag(data) -> bool:
	return data is Dictionary and data.has("ase_layer") and swap_of.has(data["ase_layer"])


## A swap image dropped anywhere that is not a part (empty space, a group, a map) is pulled back
## out of its group.
func _can_drop(_at: Vector2, data, idx: int) -> bool:
	out_zone.add_theme_stylebox_override("panel", _zone_box)
	var t := _drop_target(data, idx)
	_set_hover(t)
	return t >= 0 or _is_swap_drag(data)


func _drop(_at: Vector2, data, idx: int) -> void:
	var t := _drop_target(data, idx)
	if t >= 0:
		group_as_swap(data["ase_layer"], t)
	elif _is_swap_drag(data):
		ungroup(data["ase_layer"])


func _can_drop_out(_at: Vector2, data) -> bool:
	_set_hover(-1)
	return _is_swap_drag(data)


func _drop_out(_at: Vector2, data) -> void:
	ungroup(data["ase_layer"])


## Makes layer `src` (and any swaps it had) a swap image of layer `target`'s part.
func group_as_swap(src: int, target: int) -> void:
	if target < 0 or src == target:
		return
	_save_state()
	for k in swap_of.keys():
		if swap_of[k] == src:
			swap_of[k] = target
	swap_of[src] = target
	_state[src] = true
	_rebuild_list.call_deferred()


func ungroup(src: int) -> void:
	_save_state()
	swap_of.erase(src)
	_state[src] = true
	_rebuild_list.call_deferred()


func _build_tree() -> Array:
	var roots: Array = []
	var stack: Array = []  # nodes {layer, children}
	for l in doc["layers"]:
		var node := {"layer": l, "children": []}
		while stack.size() > 0 and stack[stack.size() - 1]["layer"]["level"] >= l["level"]:
			stack.pop_back()
		if stack.is_empty():
			roots.append(node)
		else:
			stack[stack.size() - 1]["children"].append(node)
		if l["type"] == Ase.TYPE_GROUP:
			stack.append(node)
	return roots


func _add_rows(nodes: Array) -> void:
	for i in range(nodes.size() - 1, -1, -1):
		var l: Dictionary = nodes[i]["layer"]
		if not swap_of.has(l["index"]):
			_add_row(l)
			for j in range(doc["layers"].size() - 1, -1, -1):
				if swap_of.get(j, -1) == l["index"]:
					_add_row(doc["layers"][j], l)
		_add_rows(nodes[i]["children"])


func _add_row(l: Dictionary, swap_target: Dictionary = {}) -> void:
	var idx: int = l["index"]
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	panel.add_child(hb)
	var indent := Control.new()
	indent.custom_minimum_size = Vector2(16 * int(l["level"]) + (22 if not swap_target.is_empty() else 0), 0)
	hb.add_child(indent)
	var cb := CheckBox.new()
	cb.focus_mode = Control.FOCUS_NONE
	cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb.clip_text = true
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(40, 40)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	match int(l["type"]):
		_ when not swap_target.is_empty():
			cb.text = "↳ %s  (%s의 교체용)" % [l["name"], swap_target["name"]]
			cb.tooltip_text = "체크를 풀면 따로 가져오는 파츠로 돌아가요"
			cb.add_theme_color_override("font_color", Ui.c("accent"))
			cb.add_theme_color_override("font_pressed_color", Ui.c("accent"))
			cb.add_theme_color_override("font_hover_pressed_color", Ui.c("accent"))
			cb.button_pressed = true
			cb.toggled.connect(func(v):
				if not v:
					ungroup(idx))
		Ase.TYPE_GROUP:
			cb.text = "▾ " + l["name"]
			cb.add_theme_color_override("font_color", Ui.c("sub"))
			cb.button_pressed = l["visible"]
			cb.toggled.connect(func(v): _set_group(l, v))
			thumb.visible = false
		Ase.TYPE_TILEMAP:
			cb.text = l["name"] + "  (타일맵, 지원 안 함)"
			cb.disabled = true
		_ when not _map_role(l).is_empty():
			var role := _map_role(l)
			cb.text = "%s  (%s의 %s)" % [l["name"], role[1], "노멀맵" if role[0] == "normal" else "라이트 마스크"]
			cb.disabled = true
			cb.add_theme_color_override("font_disabled_color", Ui.c("accent"))
			r_map_rows.append(l["index"])
		_:
			cb.text = l["name"]
			var off_by_default: bool = (not l["visible"]) or (l["flags"] & Ase.LAYER_BACKGROUND) != 0 or (l["flags"] & Ase.LAYER_REFERENCE) != 0
			cb.button_pressed = bool(_state.get(idx, not off_by_default))
			if not l["visible"]:
				cb.text += "  (숨김)"
			elif (l["flags"] & Ase.LAYER_BACKGROUND) != 0:
				cb.text += "  (배경)"
			cb.toggled.connect(func(_v): _update_count())
	hb.add_child(cb)
	hb.add_child(thumb)
	_list.add_child(panel)
	thumb.mouse_filter = Control.MOUSE_FILTER_STOP
	for c in [panel, cb, thumb]:
		c.set_drag_forwarding(_drag.bind(idx), _can_drop.bind(idx), _drop.bind(idx))
	rows.append({"layer": l, "check": cb, "thumb": thumb, "panel": panel, "swap": not swap_target.is_empty()})


func _set_group(group: Dictionary, on: bool) -> void:
	## toggles every layer inside this group: in the file they follow the group with a higher level
	var gi: int = group["index"]
	var lvl: int = group["level"]
	for i in range(gi + 1, doc["layers"].size()):
		var l: Dictionary = doc["layers"][i]
		if l["level"] <= lvl:
			break
		for r in rows:
			if r["layer"]["index"] == i and not r["check"].disabled:
				r["check"].set_pressed_no_signal(on)
	_update_count()


func _set_all(on: bool) -> void:
	for r in rows:
		if not r["check"].disabled:
			r["check"].set_pressed_no_signal(on)
	_update_count()


func _refresh_thumbs() -> void:
	for r in rows:
		if r["layer"]["type"] != Ase.TYPE_NORMAL:
			continue
		var cb: CheckBox = r["check"]
		if not r.has("text"):
			r["text"] = cb.text
		var img := Ase.layer_image(doc, r["layer"]["index"], frame)
		var used := img.get_used_rect()
		if r["swap"]:
			r["thumb"].texture = ImageTexture.create_from_image(img.get_region(used)) if used.size.x > 0 else null
			continue
		if r["layer"]["index"] in r_map_rows:  # maps are attached automatically, never parts
			r["thumb"].texture = ImageTexture.create_from_image(img.get_region(used)) if used.size.x > 0 else null
			continue
		if used.size.x > 0 and used.size.y > 0:
			r["thumb"].texture = ImageTexture.create_from_image(img.get_region(used))
			if cb.disabled:  # was empty on another frame
				cb.disabled = false
				cb.text = r["text"]
				cb.set_pressed_no_signal(r.get("was_on", true))
		else:
			r["thumb"].texture = null
			if not cb.disabled:
				r["was_on"] = cb.button_pressed
			cb.disabled = true
			cb.set_pressed_no_signal(false)
			cb.text = r["text"] + "  (이 프레임엔 비어 있음)"
	_update_count()


func _update_count() -> void:
	var n := 0
	var sw := 0
	for r in rows:
		if r["layer"]["type"] == Ase.TYPE_NORMAL and r["check"].button_pressed:
			if r["swap"]:
				sw += 1
			else:
				n += 1
	_count_label.text = "%d개 선택" % n + ("  ·  교체용 %d개" % sw if sw > 0 else "")
	get_ok_button().disabled = n == 0
	get_ok_button().text = "%d개 가져오기" % n if n > 0 else "가져오기"


## Selected layers as [name, full-canvas Image], back (bottom) to front (top).
func selected_items() -> Array:
	var out: Array = []
	for l in doc["layers"]:
		if l["type"] != Ase.TYPE_NORMAL or swap_of.has(l["index"]):
			continue
		for r in rows:
			if r["layer"]["index"] == l["index"] and r["check"].button_pressed:
				var item := _item(l)
				var swaps: Array = []
				for j in range(doc["layers"].size()):  # back to front like the parts
					if swap_of.get(j, -1) == l["index"]:
						swaps.append(_item(doc["layers"][j]))
				item.append(swaps)
				out.append(item)
	return out


## [name, full-canvas Image, source, maps] for one layer.
func _item(l: Dictionary) -> Array:
	var src := {"kind": "aseprite", "path": source_path, "layer": l["name"], "group": l["group_path"], "frame": frame}
	var maps := {"normal": null, "mask": null}
	for role in ["normal", "mask"]:
		var ml := _map_of(l, role)
		if not ml.is_empty():
			src[role + "_layer"] = ml["name"]
			maps[role] = Ase.layer_image(doc, ml["index"], frame)
	return [l["name"], Ase.layer_image(doc, l["index"], frame), src, maps]


func _on_confirmed() -> void:
	picked.emit(selected_items())
	queue_free()
