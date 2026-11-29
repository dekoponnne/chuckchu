## Right-side panel: properties of the current selection.
extends VBoxContainer

const CurveEditor = preload("res://editor/curve_editor.gd")
const Chuckchu = preload("res://core/chuckchu.gd")
const RigEdit = preload("res://editor/rig_edit.gd")
const Ui = preload("res://editor/ui_theme.gd")
const NormalGen = preload("res://editor/normal_gen.gd")

var main
var _building := false


func rebuild() -> void:
	_building = true
	for c in get_children():
		remove_child(c)
		c.queue_free()
	if main.mode == "light":
		if main.sel_type == "slot" and not Chuckchu.find_slot(main.rig, main.sel_name).is_empty():
			_light_part_panel()
		else:
			_light_panel()
	elif main.sel_type == "bone" and not Chuckchu.find_bone(main.rig, main.sel_name).is_empty():
		_bone_panel()
	elif main.sel_type == "slot" and not Chuckchu.find_slot(main.rig, main.sel_name).is_empty():
		_slot_panel()
	else:
		_rig_panel()
	_building = false


# ---------------------------------------------------------------- widgets

func _title(text: String, kind: String = "") -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "TitleLabel"
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	if kind != "":
		var k := Label.new()
		k.text = kind
		k.theme_type_variation = "PillLabel"
		k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(k)
	add_child(hb)


## Divider + section heading. `aside` is shown on the right (e.g. "◆ 프레임 2에 키").
func _section(text: String, aside: String = "", aside_variation: String = "SubLabel") -> void:
	var sep := HSeparator.new()
	add_child(sep)
	var hb := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SectionLabel"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	if aside != "":
		var a := Label.new()
		a.text = aside
		a.theme_type_variation = aside_variation
		hb.add_child(a)
	add_child(hb)


func _note(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.theme_type_variation = "SubLabel"
	l.custom_minimum_size = Vector2(260, 0)
	add_child(l)


func _row(label: String, ctrl: Control) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.theme_type_variation = "SubLabel"
	l.custom_minimum_size = Vector2(76, 0)
	hb.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ctrl)
	add_child(hb)


func _num(label: String, value: float, cb: Callable, step: float = 1.0, lo: float = -100000.0, hi: float = 100000.0) -> SpinBox:
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.allow_greater = true
	sb.allow_lesser = true
	sb.value = value
	sb.value_changed.connect(func(v):
		if not _building:
			cb.call(v))
	_row(label, sb)
	return sb


## Label + slider + small number box, kept in sync. Mouse wheel over the slider nudges the value
## (Shift = 10 steps at a time). Typing in the box is still possible for exact values.
## open_ended: lo/hi only bound the slider track; the number box accepts any value.
## keyed: the value has a key at this frame (number box gets the key-coloured bar).
func _slider(label: String, value: float, cb: Callable, step: float, lo: float, hi: float, open_ended: bool = false, keyed: bool = false) -> HSlider:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.theme_type_variation = "SubLabel"
	l.custom_minimum_size = Vector2(76, 0)
	# Unity style: drag the label left/right to nudge the value finely
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	l.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	l.tooltip_text = "좌우로 드래그해서 세밀하게 조절 (Shift: 크게, Alt: 더 세밀하게)"
	hb.add_child(l)
	# values are kept to 0.01 so a small drag shows up as decimals; wheel / arrows still use `step`
	var fine := minf(step, 0.01)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = fine
	sl.allow_greater = open_ended
	sl.allow_lesser = open_ended
	sl.value = value
	sl.scrollable = false  # wheel handled below so Shift can take bigger steps
	sl.focus_mode = Control.FOCUS_NONE
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "드래그하거나 마우스 휠로 조절 (Shift+휠: 크게)"
	hb.add_child(sl)
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = fine
	sb.custom_arrow_step = step
	sb.allow_greater = open_ended
	sb.allow_lesser = open_ended
	sb.value = value
	sb.custom_minimum_size = Vector2(76, 0)
	sb.select_all_on_focus = true
	if keyed:
		sb.get_line_edit().theme_type_variation = "KeyedField"
		sb.tooltip_text = "이 프레임에 키가 있어요"
	hb.add_child(sb)
	sl.value_changed.connect(func(v):
		sb.set_value_no_signal(v)
		if not _building:
			cb.call(v))
	sb.value_changed.connect(func(v):
		sl.set_value_no_signal(v)
		if not _building:
			cb.call(v))
	sl.gui_input.connect(func(e):
		var mb := e as InputEventMouseButton
		if mb == null or not mb.pressed or not (mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]):
			return
		var d := step * (10.0 if mb.shift_pressed else 1.0)
		sl.value += d if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -d
		sl.accept_event())
	l.gui_input.connect(func(e):
		var mm := e as InputEventMouseMotion
		if mm == null or not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			return
		var per_px := step * 0.2
		if mm.shift_pressed:
			per_px *= 10.0
		elif mm.alt_pressed:
			per_px *= 0.1
		sl.value += mm.relative.x * per_px
		l.accept_event())
	add_child(hb)
	return sl


func _text(label: String, value: String, cb: Callable) -> LineEdit:
	var le := LineEdit.new()
	le.text = value
	le.text_submitted.connect(func(t): cb.call(t))
	le.focus_exited.connect(func():
		if le.text != value:
			cb.call(le.text))
	_row(label, le)
	return le


func _option(label: String, items: Array, selected: String, cb: Callable) -> OptionButton:
	## items: [[value, text], ...]
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	for it in items:
		ob.add_item(it[1])
		ob.set_item_metadata(ob.item_count - 1, it[0])
		if it[0] == selected:
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i):
		if not _building:
			cb.call(ob.get_item_metadata(i)))
	_row(label, ob)
	return ob


func _button(text: String, cb: Callable, tip: String = "", variation: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 30)
	if variation != "":
		b.theme_type_variation = variation
	b.pressed.connect(cb)
	add_child(b)
	return b


## Row of colour swatches for the outline list. The chosen one is outlined.
func _color_row(type: String, item: String, current: String) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.text = "목록 색"
	l.theme_type_variation = "SubLabel"
	l.custom_minimum_size = Vector2(76, 0)
	hb.add_child(l)
	var opts: Array = [["", "색 없음"]]
	for c in Ui.ITEM_COLORS:
		opts.append([c[1], c[0]])
	for o in opts:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = o[1]
		b.custom_minimum_size = Vector2(16, 16)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var on: bool = o[0] == current
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			var box := Ui.sb(Color(o[0]) if o[0] != "" else Ui.c("field"), 3, 0, 0)
			box.border_color = Ui.c("strong") if on or st.begins_with("hover") else (Ui.c("mute") if o[0] == "" else Color(0, 0, 0, 0))
			box.set_border_width_all(2 if on else 1)
			b.add_theme_stylebox_override(st, box)
		var hex: String = o[0]
		b.pressed.connect(func(): main.set_item_color(type, item, hex))
		hb.add_child(b)
	add_child(hb)


func _space() -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, 8)
	add_child(c)


# ---------------------------------------------------------------- panels

func _rig_panel() -> void:
	var rig: Dictionary = main.rig
	_title("캐릭터")
	_text("이름", rig["name"], func(t):
		rig["name"] = RigEdit.clean_name(t)
		main.commit())
	_num("FPS", rig["fps"], func(v):
		rig["fps"] = maxf(1.0, v)
		main.commit()
		main.refresh_pose(), 1.0, 1.0, 120.0)
	_note("초당 프레임 수. 도트 애니메이션은 보통 8~12.")
	_num("PPU (Unity)", rig["ppu"], func(v):
		rig["ppu"] = maxf(1.0, v)
		main.commit(), 1.0, 1.0, 1000.0)
	_note("Unity에서 몇 픽셀이 1칸(1m)인지. 다른 스프라이트와 같게 맞추세요.")
	_space()
	_note("이미지 %d개 · 본 %d개 · 애니메이션 %d개" % [rig["images"].size(), rig["bones"].size(), rig["animations"].size()])
	if main.mode == "setup" and rig["bones"].size() > 1 and rig["slots"].size() > 0:
		_space()
		_button("모든 이미지를 가까운 본에 연결", main.auto_bind_all, "각 이미지의 중심에서 가장 가까운 본에 붙입니다", "PrimaryButton")
	_space()
	_section("시작하기")
	_note("① 조립\n1. PNG 파츠나 Aseprite 파일을 창에 끌어다 놓기\n2. 본(B) 도구로 몸통부터 드래그해 뼈대 그리기\n3. '모든 이미지를 가까운 본에 연결'\n\n② 움직이기 (Tab)\n4. 타임라인에서 프레임 클릭 → 본을 드래그해 돌리기\n5. Space로 재생 → 파일 > 내보내기\n\n막히면 위의 '도움말'(F1)을 누르세요.")


func _bone_panel() -> void:
	var rig: Dictionary = main.rig
	var b := Chuckchu.find_bone(rig, main.sel_name)
	var name: String = b["name"]
	_title(name, "본")
	_color_row("bone", name, str(b.get("color", "")))
	if main.mode == "setup":
		_text("이름", name, func(t):
			var nn := RigEdit.rename_bone(rig, name, t)
			if nn != name:
				main.rename_hidden("bone", name, nn)
				main.sel_name = nn
				main.commit()
				main.rebuild())
		var parents: Array = [["", "(없음 - 루트)"]]
		for x in rig["bones"]:
			if x["name"] != name and not RigEdit.is_descendant(rig, x["name"], name):
				parents.append([x["name"], x["name"]])
		_option("부모", parents, b["parent"], func(v):
			if RigEdit.reparent_bone(rig, name, v):
				main.commit()
				main.rebuild())
		_section("변형")
		_bone_sliders(b, func(k: String, v: float):
			main.set_bone_values(name, {k: v})
			main.commit_soon())
		var lmax := maxf(64.0, ceilf(float(b["length"])) + 16.0)
		_slider("길이", b["length"], func(v):
			b["length"] = maxf(1.0, v)
			main.rebuild_preview_only()  # Bone2D lengths live in the built nodes; panels stay untouched
			main.commit_soon(), 1.0, 1.0, lmax, true)
		_note("항목 이름을 좌우로 끌면 소수점까지 세밀하게 바뀌어요. 슬라이더 위 휠: 한 칸씩, Shift+휠: 10칸씩.")
		_jiggle_section(b)
		_mirror_section(name)
		_space()
		_button("이 본 삭제", main.delete_selected, "Delete", "DangerButton")
		_note("자식 본과 붙은 이미지는 부모 본으로 옮겨집니다.")
	else:
		var p: Dictionary = main.pose["bones"][name]
		var anim: Dictionary = main.current_anim()
		var interp := RigEdit.interp_at(anim, "bone", name, main.key_time())
		var keyed := {}
		var tracks := RigEdit.item_tracks(anim, "bone", name)
		for prop in tracks:
			keyed[prop] = Chuckchu.find_key(tracks[prop], main.key_time()) >= 0
		if interp != "":
			_section("변형", "◆ 프레임 %d에 키" % main.frame(), "KeyLabel")
		else:
			_section("변형", "프레임 %d" % main.frame())
		_note("값을 바꾸면 이 프레임에 키가 생겨요.")
		_bone_sliders(p, func(k: String, v: float):
			main.set_bone_values(name, {k: v})
			main.timeline.queue_redraw()
			main.commit_soon(), keyed)
		var split := RigEdit.is_scale_split(anim, name)
		var sc := CheckBox.new()
		sc.text = "크기 X·Y 키 따로"
		sc.focus_mode = Control.FOCUS_NONE
		sc.button_pressed = split
		sc.tooltip_text = "켜면 크기 X와 Y에 키를 따로 넣어요. 타이밍과 곡선을 다르게 줄 수 있어요 (스파인의 X/Y 분리).\n끄면 다시 하나로 합쳐요."
		sc.toggled.connect(func(v): main.set_scale_split.call_deferred(name, v))
		add_child(sc)
		_section("키")
		if interp != "":
			_button("이 프레임 키 삭제", func(): main.timeline_delete_keys({"type": "bone", "name": name}, main.frame()))
		_button("지금 포즈로 키 추가", func(): main.timeline_insert_key({"type": "bone", "name": name}, main.frame()), "K 대신 눌러도 돼요", "PrimaryButton")
		_note("IK(K) 도구로 팔·다리 끝 본을 끌면 부모 본까지 같이 회전합니다.")
		if interp != "" or not main.timeline.sel_keys.is_empty():
			_curve_section({"type": "bone", "name": name})


## Bone transform as sliders. apply(key, value). keyed: {"pos", "rot", "scale"} -> bool (animate mode).
## How the key moves on to the next one: preset buttons + bezier editor (Spine's graph / CSS
## cubic-bezier). Works on the keys selected in the timeline, or this item's key at this frame.
## 좌우 대칭 (setup mode): mirrored copy of the bone + children + images, or match the other side.
func _mirror_section(name: String) -> void:
	_section("좌우 대칭", "본 + 자식 + 이미지", "MuteLabel")
	_option("대칭축", [["center", "캐릭터 중심선 (X=0)"], ["parent", "부모 본 위치 (세로선)"]], main.mirror_axis, main.set_mirror_axis)
	_button("좌우 대칭 복사", func(): main.mirror_bone(name), "이 본과 자식 본, 붙은 이미지를 거울상으로 복사해요. arm_l → arm_r, left → right, arm_1 → arm_2")
	var pairs := RigEdit.opposite_bones(main.rig, name)
	if not pairs.is_empty():
		_button("반대쪽에 셋업 값 맞추기", func(): main.match_opposite(name), "%s의 위치·각도를 이 본의 거울상으로 맞춰요. 이미지는 그대로예요." % ", ".join(pairs.values()))
	_note("짝 이름이 없으면 _mirror가 붙어요. 이미지는 좌우로 뒤집혀요(크기 X = -1).")


func _curve_section(row: Dictionary) -> void:
	var sel: Array = main.timeline.sel_keys
	var targets: Array = sel if not sel.is_empty() else [{"type": row["type"], "name": row["name"], "frame": main.frame()}]
	var info: Array = main.keys_interp(targets)
	if info.is_empty():
		return
	var interp: String = info[0]
	var cur: Array = info[1] if info[1] is Array and info[1].size() == 4 else [0.45, 0.0, 0.55, 1.0]
	var who := "선택한 키 %d개" % targets.size() if targets.size() > 1 else "이 키"
	_section("움직임 곡선", who + " → 다음 키", "MuteLabel")
	var presets := [
		["직선", "linear", []], ["부드럽게", "ease", []], ["천천히 시작", "curve", main.CURVE_PRESETS["ease_in"]],
		["천천히 멈춤", "curve", main.CURVE_PRESETS["ease_out"]], ["튕김", "curve", main.CURVE_PRESETS["back"]], ["계단", "step", []],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	for p in presets:
		var b := Button.new()
		b.text = p[0]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "ChipButton"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var on: bool = interp == p[1] and (p[1] != "curve" or cur == p[2])
		b.set_pressed_no_signal(on)
		b.pressed.connect(func():
			main.keys_set_interp(targets, p[1], p[2])
			rebuild())
		grid.add_child(b)
	add_child(grid)
	var ed = CurveEditor.new()
	ed.set_curve(cur, interp)
	ed.changed.connect(func(c: Array):
		main.keys_set_interp(targets, "curve", c, true))
	ed.committed.connect(func(_c: Array):
		rebuild.call_deferred())
	add_child(ed)
	var tip := "아래 곡선의 동그란 손잡이 두 개를 끌어서 모양을 바꿔요. 가로는 시간, 세로는 진행. 위로 넘치게 하면 튕겨요."
	if interp != "curve":
		tip = "프리셋을 누르거나, 곡선을 고르면 손잡이로 직접 조절할 수 있어요."
		var make := Button.new()
		make.text = "이 모양에서 곡선 직접 조절하기"
		make.focus_mode = Control.FOCUS_NONE
		make.theme_type_variation = "GhostButton"
		make.pressed.connect(func():
			var start: Array = {"linear": [0.33, 0.33, 0.67, 0.67], "ease": [0.45, 0.0, 0.55, 1.0], "step": [0.0, 0.0, 1.0, 0.0]}.get(interp, cur)
			main.keys_set_interp(targets, "curve", start)
			rebuild())
		add_child(make)
	_note(tip)


## 흔들림: the bone's tip follows its animated spot like a spring (lags, overshoots, settles).
func _jiggle_section(b: Dictionary) -> void:
	var name: String = b["name"]
	var on: bool = b.has("jiggle")
	_section("흔들림", "재생하면 저절로", "MuteLabel")
	var cb := CheckBox.new()
	cb.text = "흔들림 켜기"
	cb.focus_mode = Control.FOCUS_NONE
	cb.button_pressed = on
	cb.tooltip_text = "캐릭터가 움직이면 이 본이 한 박자 늦게 따라오고 출렁여요. 망토·머리카락·꼬리·귀·팔에 좋아요."
	cb.toggled.connect(func(v): main.set_bone_jiggle.call_deferred(name, v))
	add_child(cb)
	if not on:
		return
	var j: Dictionary = b["jiggle"]
	_slider("탄성", j.get("stiff", 0.18), func(v): main.set_jiggle_value(name, "stiff", v), 0.01, 0.02, 1.0)
	_slider("감쇠", j.get("damp", 0.12), func(v): main.set_jiggle_value(name, "damp", v), 0.01, 0.0, 0.6)
	_slider("중력", j.get("grav", 0.0), func(v): main.set_jiggle_value(name, "grav", v), 0.01, -1.0, 1.0, true)
	_note("탄성: 낮을수록 느슨하게 늦게 따라와요. 감쇠: 낮을수록 오래 출렁여요. 중력: 아래로 처지는 힘.\n움직이기 모드에서 재생하면 미리 볼 수 있고, ⋯ > 흔들림 키로 굽기로 키가 돼요(게임·스프라이트시트에 들어가는 건 구운 키예요).")


func _bone_sliders(src: Dictionary, apply: Callable, keyed: Dictionary = {}) -> void:
	var span := func(v: float) -> Array:  # track of at least ±64 px, always around the current value
		return [minf(-64.0, floorf(v) - 16.0), maxf(64.0, ceilf(v) + 16.0)]
	var rx: Array = span.call(float(src["x"]))
	var ry: Array = span.call(float(src["y"]))
	var r: float = src["rot"]
	var rlo := minf(-180.0, floorf(r) - 30.0)
	var rhi := maxf(180.0, ceilf(r) + 30.0)
	_slider("X", src["x"], func(v): apply.call("x", v), 0.5, rx[0], rx[1], true, keyed.get("pos", false))
	_slider("Y", src["y"], func(v): apply.call("y", v), 0.5, ry[0], ry[1], true, keyed.get("pos", false))
	_slider("회전", r, func(v): apply.call("rot", v), 0.5, rlo, rhi, true, keyed.get("rot", false))
	_slider("크기 X", src["sx"], func(v): apply.call("sx", v), 0.05, -4.0, 4.0, true, keyed.get("scale_x", keyed.get("scale", false)))
	_slider("크기 Y", src["sy"], func(v): apply.call("sy", v), 0.05, -4.0, 4.0, true, keyed.get("scale_y", keyed.get("scale", false)))


func _slot_panel() -> void:
	var rig: Dictionary = main.rig
	var s := Chuckchu.find_slot(rig, main.sel_name)
	var name: String = s["name"]
	_title(name, "이미지")
	_color_row("slot", name, str(s.get("color", "")))
	var att_items: Array = [["", "(숨김)"]]
	for an in s["attachments"]:
		att_items.append([an, an])
	if main.mode == "animate":
		var ps: Dictionary = main.pose["slots"][name]
		_note("프레임 %d의 값입니다. 바꾸면 키가 생깁니다." % main.frame())
		_option("보일 이미지", att_items, ps["attachment"], func(v): main.set_slot_attachment(name, v))
		_num("그리기 순서", ps["order"], func(v): main.set_slot_order_key(name, int(v)), 1.0, -100.0, 1000.0)
		_note("기본 순서는 왼쪽 목록의 위치(아래부터 0)입니다.")
		var anim: Dictionary = main.current_anim()
		if RigEdit.interp_at(anim, "slot", name, main.key_time()) != "":
			_button("이 프레임 키 삭제", func(): main.timeline_delete_keys({"type": "slot", "name": name}, main.frame()))
		return

	_text("이름", name, func(t):
		var nn := RigEdit.rename_slot(rig, name, t)
		if nn != name:
			main.rename_hidden("slot", name, nn)
			main.sel_name = nn
			main.commit()
			main.rebuild())
	var bones: Array = []
	for b in rig["bones"]:
		bones.append([b["name"], b["name"]])
	_option("붙을 본", bones, s["bone"], func(v):
		RigEdit.set_slot_bone(rig, name, v)
		main.commit()
		main.rebuild())
	_note("이 이미지는 '붙을 본'을 따라 움직입니다.")
	var shown: Dictionary = s["attachments"].get(s["attachment"], {})
	var src: Dictionary = rig.get("sources", {}).get(shown.get("image", ""), {})
	if not src.is_empty():
		var what: String = src["path"].get_file()
		if src.get("kind", "") == "aseprite":
			what = "%s 의 '%s' 레이어" % [what, src.get("layer", "")]
		_note("원본: %s\n원본 파일을 저장하면 여기에도 자동으로 반영돼요." % what)
	_option("기본 이미지", att_items, s["attachment"], func(v): main.set_slot_attachment(name, v))
	_button("교체용 이미지 추가", func(): main._ask_import_images(name), "눈 깜빡임, 손 모양처럼 애니메이션 중에 바꿔 끼울 이미지")
	_button("교체용 이미지 클립보드에서 붙여넣기", func(): main.paste_swap_image(name), "Aseprite에서 Ctrl+C로 복사한 그림을 '%s_2' 같은 이름으로 넣어요 (Ctrl+V)" % name)
	_space()

	var a: Dictionary = s["attachments"].get(s["attachment"], {})
	if a.is_empty():
		_note("보이는 이미지가 없습니다.")
	elif a["type"] == "sprite":
		_section("위치 · 회전 · 크기", "붙은 본 기준", "MuteLabel")
		# sliders move the part live; one undo step once the value settles
		var set_att := func(k: String, v: float):
			main.set_attachment_values(name, {k: v})
			main.commit_soon()
		var px := func(v: float) -> Array:  # slider track: at least ±64 px, always around the current value
			return [minf(-64.0, floorf(v) - 16.0), maxf(64.0, ceilf(v) + 16.0)]
		var rx: Array = px.call(float(a["x"]))
		var ry: Array = px.call(float(a["y"]))
		_slider("X", a["x"], func(v): set_att.call("x", v), 0.5, rx[0], rx[1], true)
		_slider("Y", a["y"], func(v): set_att.call("y", v), 0.5, ry[0], ry[1], true)
		_slider("회전", a["rot"], func(v): set_att.call("rot", v), 0.5, -180.0, 180.0, true)
		_slider("크기 X", a["sx"], func(v): set_att.call("sx", v), 0.05, -4.0, 4.0, true)
		_slider("크기 Y", a["sy"], func(v): set_att.call("sy", v), 0.05, -4.0, 4.0, true)
		_note("항목 이름을 좌우로 끌면 소수점까지 세밀하게 바뀌어요. 슬라이더 위 휠: 한 칸씩, Shift+휠: 10칸씩. 크기를 -1로 하면 뒤집혀요.")
		_space()
		_section("휘게 만들기 (메시)")
		_note("망토·꼬리·머리카락처럼 휘어야 하는 부분만 메시로 바꾸세요. 격자 크기가 작을수록 부드럽게 휩니다.")
		_num("격자(px)", main.mesh_grid, func(v): main.mesh_grid = int(v), 1.0, 1.0, 64.0)
		_button("메시로 변환", func(): main.convert_to_mesh(name, main.mesh_grid), "", "TintButton")
	else:
		_section("메시 (점 %d개)" % int(a["verts"].size() / 2.0))
		_num("격자(px)", a.get("grid", main.mesh_grid), func(v): main.mesh_grid = int(v), 1.0, 1.0, 64.0)
		_button("격자 다시 만들기", func(): main.convert_to_mesh(name, main.mesh_grid))
		_button("자동 웨이트", main.auto_weight_selected, "이 슬롯의 본, 그 부모와 자식 본 기준으로 거리에 따라 자동 계산")
		_button("스프라이트로 되돌리기", func(): main.mesh_to_sprite(name))
		_space()
		_section("웨이트 칠하기 (W)")
		var wb: Array = []
		for b in rig["bones"]:
			wb.append([b["name"], b["name"]])
		_option("칠할 본", wb, main.paint_bone, func(v):
			main.paint_bone = v
			main.overlay.queue_redraw())
		_num("반경(px)", main.brush_radius, func(v):
			main.brush_radius = v
			main.overlay.queue_redraw(), 0.5, 0.5, 200.0)
		_num("강도", main.brush_strength, func(v): main.brush_strength = v, 0.05, 0.05, 1.0)
		_note("빨강 = 이 본을 100% 따라감, 파랑 = 0%. Shift+드래그로 빼기.")
	_space()
	_button("이 이미지 삭제", main.delete_selected, "Delete", "DangerButton")


# ---------------------------------------------------------------- ③ 빛

func _check(label: String, on: bool, cb: Callable, tip: String = "") -> CheckBox:
	var c := CheckBox.new()
	c.text = label
	c.button_pressed = on
	c.tooltip_text = tip
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(v):
		if not _building:
			cb.call(v))
	add_child(c)
	return c


func _light_panel() -> void:
	var L = main.lighting
	_title("빛 (노멀맵)")
	_note("노멀맵은 그림의 각 면이 어느 쪽을 보는지 적은 지도예요. 켜면 빛이 오는 방향에 따라 파츠에 입체감이 생겨요.")
	_check("노멀맵 사용", L.enabled(), func(v):
		L.cfg()["enabled"] = v
		L.regen_all()
		main.commit()
		main.rebuild(), "끄면 노멀맵을 만들지도, 내보내지도 않아요")
	if not L.enabled():
		_note("켜면 모든 파츠의 노멀맵과 라이트 마스크가 자동으로 만들어져요. Aseprite에 '파츠이름_n' 레이어를 그려 두면 그 그림을 우선 써요.")
		return
	var l: Dictionary = L.cfg()["light"]
	_option("보기", [["0", "최종 (빛 적용)"], ["1", "원본"], ["2", "노멀맵"], ["3", "라이트 마스크"]], str(L.view), func(v):
		L.view = int(v)
		L.update_uniforms())
	_check("빛이 마우스 따라가기", L.follow, func(v):
		L.follow = v
		main._update_status())
	_section("미리보기 빛")
	var cp := ColorPickerButton.new()
	cp.color = Color(str(l["color"]))
	cp.edit_alpha = false
	cp.custom_minimum_size = Vector2(0, 34)
	cp.color_changed.connect(func(c):
		l["color"] = c.to_html(false)
		L.update_uniforms())
	cp.popup_closed.connect(main.commit)
	_row("빛 색", cp)
	# sliders update the preview live; the undo step is saved once the value stops changing
	var set_light := func(k: String, v: float):
		l[k] = v
		L.update_uniforms()
		main.commit_soon()
	_slider("세기", l["power"], func(v): set_light.call("power", v), 0.1, 0.0, 25.0)
	_slider("범위(px)", l["falloff"], func(v): set_light.call("falloff", v), 1.0, 5.0, 400.0)
	_slider("높이(px)", l["height"], func(v): set_light.call("height", v), 1.0, 1.0, 300.0)
	_slider("환경광", l["ambient"], func(v): set_light.call("ambient", v), 0.01, 0.0, 1.0)
	_slider("마스크 반영", l["mask_mix"], func(v): set_light.call("mask_mix", v), 0.01, 0.0, 1.0)
	_note("미리보기 빛은 확인용이에요. 게임에는 노멀맵과 라이트 마스크만 들어가요.")
	_section("파츠")
	_note("캔버스에서 파츠를 클릭하면 그 파츠의 노멀맵 설정이 열려요.")
	_button("모든 파츠 다시 만들기", func():
		L.regen_all()
		main.rebuild())


func _light_part_panel() -> void:
	var L = main.lighting
	var s := Chuckchu.find_slot(main.rig, main.sel_name)
	var a: Dictionary = s["attachments"].get(s["attachment"], {})
	_title(s["name"])
	_note("이 파츠의 노멀맵")
	if a.is_empty():
		_note("보이는 이미지가 없어요.")
		return
	if not L.enabled():
		_note("빈 곳을 클릭해서 '노멀맵 사용'을 먼저 켜 주세요.")
		return
	var image: String = a["image"]
	var p: Dictionary = L.part(image)

	var thumbs := HBoxContainer.new()
	thumbs.add_theme_constant_override("separation", 8)
	var trs: Array = []
	for t in [["원본", main.textures.get(image)], ["노멀맵", L.normal_tex.get(image)], ["마스크", L.mask_tex.get(image)]]:
		var v := VBoxContainer.new()
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(76, 76)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.texture = t[1]
		var bg := PanelContainer.new()
		bg.theme_type_variation = "Field"
		bg.add_child(tr)
		v.add_child(bg)
		var lb := Label.new()
		lb.text = t[0]
		lb.theme_type_variation = "SubLabel"
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(lb)
		thumbs.add_child(v)
		trs.append(tr)
	add_child(thumbs)

	var apply := func():
		L.regen(image)
		main.commit()
		main.rebuild_preview_only()
		trs[1].texture = L.normal_tex.get(image)
		trs[2].texture = L.mask_tex.get(image)
	var sources: Array = [["auto", "자동 생성"]]
	if L.layer_normals.has(image):
		sources.append(["layer", "Aseprite에서 그린 것 (_n)"])
	sources.append(["off", "끄기 (평평하게)"])
	_option("노멀맵", sources, p.get("source", "auto"), func(v):
		p["source"] = v
		apply.call()
		rebuild())
	var src: String = p.get("source", "auto")
	if src == "off":
		_note("빛이 이 파츠를 정면에서 비추는 것처럼 평평하게 받아요.")
		return
	if src == "auto":
		_option("프리셋", [["character", "캐릭터"], ["object", "물체"], ["architecture", "건물"], ["terrain", "지형"]], p["preset"], func(v):
			var d := NormalGen.default_settings(v)
			for k in ["preset", "strength", "facets", "edge", "floor", "cavity"]:
				p[k] = d[k]
			apply.call()
			rebuild())
		_num("형태 강도", p["strength"], func(v):
			p["strength"] = v
			apply.call(), 5.0, 0.0, 200.0)
		_num("노멀 강도", p["normal_strength"], func(v):
			p["normal_strength"] = v
			apply.call(), 5.0, 0.0, 300.0)
		_num("가장자리 폭", p["edge"], func(v):
			p["edge"] = int(v)
			apply.call(), 1.0, 0.0, 6.0)
		_num("면 나누기", p["facets"], func(v):
			p["facets"] = v
			apply.call(), 5.0, 0.0, 100.0)
		_check("외곽선은 옆 면을 따라가기", p["merge"], func(v):
			p["merge"] = v
			apply.call(), "어두운 외곽선을 입체로 보지 않고 바로 옆 면과 같은 방향으로 만들어요")
		_note("같은 색으로 이어진 픽셀을 한 면으로 보고 방향을 정해요. 마음에 안 들면 Aseprite에 '%s_n' 레이어를 그려 넣으세요." % s["name"])
	else:
		_note("Aseprite의 노멀맵 레이어를 쓰고 있어요. Aseprite에서 고쳐 저장하면 바로 바뀌어요.")

	_section("라이트 마스크")
	if L.layer_masks.has(image) and src == "layer":
		_note("Aseprite의 '_m' 레이어를 쓰고 있어요.")
	else:
		_check("라이트 마스크 사용", p["mask"], func(v):
			p["mask"] = v
			apply.call()
			rebuild(), "빛을 얼마나 받을지 정하는 흑백 지도. 어두운 색 부분이 빛을 덜 받아요")
		if p["mask"]:
			_num("음영 강도", p["mask_strength"], func(v):
				p["mask_strength"] = v
				apply.call(), 5.0, 0.0, 100.0)
			_num("가장 어둡게", p["floor"], func(v):
				p["floor"] = v
				apply.call(), 5.0, 0.0, 255.0)
			_num("가장 밝게", p["ceiling"], func(v):
				p["ceiling"] = v
				apply.call(), 5.0, 0.0, 255.0)
			_num("움푹한 곳 어둡게", p["cavity"], func(v):
				p["cavity"] = v
				apply.call(), 5.0, 0.0, 100.0)
	_space()
	_button("이 파츠 기본값으로", func():
		var d := NormalGen.default_settings(p.get("preset", "character"))
		for k in d:
			if k != "source":
				p[k] = d[k]
		apply.call()
		rebuild())
