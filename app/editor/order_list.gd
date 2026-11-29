## 그리기 순서 list. The top row is drawn in front. Click a row to select it. Drag a row and the
## other rows slide apart to open a gap where it will land; release to drop it there.
## Lives inside a ScrollContainer and scrolls by itself when a drag nears the top or bottom edge.
extends Control

const Ui = preload("res://editor/ui_theme.gd")
const Chuckchu = preload("res://core/chuckchu.gd")

const ROW_H := 24.0
const DRAG_START := 4.0
const EDGE := 28.0

var main
var names: Array = []          # display order, front first
var _y := {}                   # name -> animated row top
var _press: Dictionary = {}    # {"name", "y0", "grab"} while the mouse button is held
var _drag := false
var _drag_y := 0.0
var _target := -1              # gap index among the other rows


func _ready() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "끌어서 앞뒤 순서를 바꿔요. 위에 있을수록 앞에 그려져요."
	set_process(false)


func refresh() -> void:
	var now: Array = main.draw_order_now()
	if now == names and not names.is_empty():
		queue_redraw()
		return
	names = now
	var keep := {}
	for i in names.size():
		keep[names[i]] = _y.get(names[i], i * ROW_H)
	_y = keep
	custom_minimum_size.y = names.size() * ROW_H + 4.0
	set_process(true)
	queue_redraw()


func _row_at(y: float) -> int:
	var i := int(floor(y / ROW_H))
	return i if i >= 0 and i < names.size() else -1


## Where each row should sit right now (with a gap at _target while dragging).
func _layout() -> Dictionary:
	var out := {}
	if not _drag:
		for i in names.size():
			out[names[i]] = i * ROW_H
		return out
	var k := 0
	for n in names:
		if n == _press["name"]:
			continue
		out[n] = (k + (1 if k >= _target else 0)) * ROW_H
		k += 1
	return out


func _calc_target() -> int:
	var center := _drag_y - float(_press["grab"]) + ROW_H * 0.5
	return clampi(int(floor(center / ROW_H)), 0, names.size() - 1)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			var i := _row_at(mb.position.y)
			if i >= 0:
				_press = {"name": names[i], "y0": mb.position.y, "grab": mb.position.y - i * ROW_H}
				main.select.call_deferred("slot", names[i])
		else:
			if _drag and _target >= 0:
				var n: String = _press["name"]
				_y[n] = _drag_y - float(_press["grab"])
				main.move_slot_to.call_deferred(n, _target)
			_press = {}
			_drag = false
			_target = -1
			set_process(true)
			queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and not _press.is_empty():
		var mm := event as InputEventMouseMotion
		if not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			return  # only a held left button drags
		var y := mm.position.y
		if not _drag and absf(y - float(_press["y0"])) > DRAG_START:
			_drag = true
			set_process(true)
		if _drag:
			_drag_y = y
			_target = _calc_target()
			queue_redraw()
		accept_event()


func _process(delta: float) -> void:
	if _drag:
		_autoscroll(delta)
	var want := _layout()
	var moving := false
	var f := 1.0 - exp(-delta * 18.0)
	for n in want:
		var cur: float = _y.get(n, want[n])
		var nv := lerpf(cur, want[n], f)
		if absf(nv - want[n]) < 0.3:
			nv = want[n]
		else:
			moving = true
		_y[n] = nv
	queue_redraw()
	if not moving and not _drag:
		set_process(false)


func _autoscroll(delta: float) -> void:
	var sc := get_parent() as ScrollContainer
	if sc == null:
		return
	var m := _drag_y + position.y  # pointer y inside the scroll view (position.y = -scroll)
	var speed := 0.0
	if m < EDGE:
		speed = -(EDGE - m) * 12.0
	elif m > sc.size.y - EDGE:
		speed = (m - (sc.size.y - EDGE)) * 12.0
	if speed != 0.0:
		var old := sc.scroll_vertical
		sc.scroll_vertical += int(speed * delta)
		_drag_y += sc.scroll_vertical - old  # content moved under a still pointer
		_target = _calc_target()


func _row(n: String, y: float, lifted: bool) -> void:
	var w := size.x
	var s := Chuckchu.find_slot(main.rig, n)
	var hex := str(s.get("color", ""))
	var r := Rect2(0, y, w, ROW_H)
	if lifted:
		draw_rect(Rect2(r.position + Vector2(0, 3), r.size), Color(0, 0, 0, 0.25))
		draw_rect(r, Color(hex) if hex != "" else Ui.c("ctl"))
		draw_rect(r, Ui.c("accent"), false, 1.0)
	elif hex != "":
		draw_rect(r, Color(hex))
	var selected: bool = main.sel_type == "slot" and main.sel_name == n
	if selected and not lifted:
		draw_rect(r, Ui.c("sel"))
	var txt := Color.WHITE if hex != "" else (Ui.c("sel_text") if selected else Ui.c("text"))
	if main.is_hidden("slot", n):
		txt = Color(txt, 0.4)
	draw_rect(Rect2(10, y + ROW_H * 0.5 - 3.5, 7, 7), txt if hex != "" else Ui.c("slot_text"))
	var font := get_theme_default_font()
	draw_string(font, Vector2(24, y + ROW_H * 0.5 + Ui.FS * 0.4), n, HORIZONTAL_ALIGNMENT_LEFT, w - 30, Ui.FS, txt)
	if not lifted:
		draw_line(Vector2(0, y + ROW_H - 0.5), Vector2(w, y + ROW_H - 0.5), Ui.c("line"))


func _draw() -> void:
	if main == null:
		return
	var dragged: String = _press.get("name", "") if _drag else ""
	if _drag and _target >= 0:
		var gap := Rect2(1, _target * ROW_H + 1, size.x - 2, ROW_H - 2)
		draw_rect(gap, Color(Ui.c("accent"), 0.12))
		draw_rect(gap, Color(Ui.c("accent"), 0.7), false, 1.0)
	for n in names:
		if n != dragged:
			_row(n, _y.get(n, 0.0), false)
	if dragged != "":
		_row(dragged, clampf(_drag_y - float(_press["grab"]), -ROW_H * 0.5, size.y - ROW_H * 0.5), true)
