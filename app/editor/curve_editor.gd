## Bezier easing editor (like Spine's graph / CSS cubic-bezier): a square from start key (bottom
## left) to next key (top right). Drag the two handles; a dot on the right replays the motion.
extends Control

const Chuckchu = preload("res://core/chuckchu.gd")
const Ui = preload("res://editor/ui_theme.gd")

signal changed(c: Array)    # while dragging
signal committed(c: Array)  # handle released

const Y_LO := -0.35  # visible progress range (room for overshoot)
const Y_HI := 1.35
const PAD := 10.0
const BAR_W := 18.0

var c: Array = [0.25, 0.1, 0.25, 1.0]
var active := true  # false: shows a straight line / steps, not editable
var mode := "curve"  # curve | linear | step | ease
var _drag := -1
var _t := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(0, 170)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func set_curve(new_c: Array, new_mode: String) -> void:
	c = new_c.duplicate()
	mode = new_mode
	queue_redraw()


func _box() -> Rect2:
	var side := minf(size.x - BAR_W - PAD * 3, size.y - PAD * 2)
	return Rect2(PAD, PAD, side, side)


func _to_screen(p: Vector2) -> Vector2:
	var b := _box()
	return Vector2(b.position.x + p.x * b.size.x, b.position.y + (Y_HI - p.y) / (Y_HI - Y_LO) * b.size.y)


func _to_curve(s: Vector2) -> Vector2:
	var b := _box()
	return Vector2(clampf((s.x - b.position.x) / b.size.x, 0.0, 1.0),
		clampf(Y_HI - (s.y - b.position.y) / b.size.y * (Y_HI - Y_LO), -1.0, 2.0))


func value_at(x: float) -> float:
	match mode:
		"step":
			return 0.0 if x < 1.0 else 1.0
		"linear":
			return x
		"ease":
			return Chuckchu.ease_inout(x)
	return Chuckchu.bezier_ease(x, c)


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_t = fmod(_t + delta, 1.6)
		queue_redraw()


func _draw() -> void:
	var b := _box()
	draw_rect(b, Ui.c("field"))
	var grid := Ui.c("cellline")
	for i in range(1, 4):
		var x := b.position.x + b.size.x * i / 4.0
		draw_line(Vector2(x, b.position.y), Vector2(x, b.end.y), grid)
	# start (0) and end (1) levels
	for y in [0.0, 1.0]:
		var sy := _to_screen(Vector2(0, y)).y
		draw_line(Vector2(b.position.x, sy), Vector2(b.end.x, sy), Ui.c("line"), 1.0)
	draw_rect(b, Ui.c("field_border"), false, 1.0)
	# straight line for reference
	draw_line(_to_screen(Vector2(0, 0)), _to_screen(Vector2(1, 1)), Color(Ui.c("mute"), 0.5), 1.0)
	# the curve
	var pts := PackedVector2Array()
	for i in 49:
		var x := i / 48.0
		pts.append(_to_screen(Vector2(x, value_at(x))))
	if mode == "step":
		pts = PackedVector2Array([_to_screen(Vector2(0, 0)), _to_screen(Vector2(1, 0)), _to_screen(Vector2(1, 1))])
	draw_polyline(pts, Ui.c("accent"), 2.0, true)
	if mode == "curve":
		var p0 := _to_screen(Vector2(0, 0))
		var p3 := _to_screen(Vector2(1, 1))
		var h1 := _to_screen(Vector2(c[0], c[1]))
		var h2 := _to_screen(Vector2(c[2], c[3]))
		draw_line(p0, h1, Ui.c("sub"), 1.0, true)
		draw_line(p3, h2, Ui.c("sub"), 1.0, true)
		for h in [[h1, 0], [h2, 1]]:
			var hot: bool = _drag == h[1]
			draw_circle(h[0], 6.0 if hot else 5.0, Ui.c("strong") if hot else Ui.c("panel"))
			draw_arc(h[0], 5.0, 0, TAU, 20, Ui.c("accent"), 2.0, true)
	draw_circle(_to_screen(Vector2(0, 0)), 3.0, Ui.c("sub"))
	draw_circle(_to_screen(Vector2(1, 1)), 3.0, Ui.c("sub"))
	# replay: the dot moves in time (x) on the curve; the side bar shows the value
	var tt := clampf((_t - 0.2) / 1.0, 0.0, 1.0)
	var v := value_at(tt)
	draw_circle(_to_screen(Vector2(tt, v)), 3.5, Ui.c("key"))
	var bar := Rect2(b.end.x + PAD, b.position.y, BAR_W, b.size.y)
	draw_rect(bar, Ui.c("field"))
	draw_rect(bar, Ui.c("field_border"), false, 1.0)
	var by := _to_screen(Vector2(0, v)).y
	draw_rect(Rect2(bar.position.x + 2, by - 3, BAR_W - 4, 6), Ui.c("key"))


func _gui_input(event: InputEvent) -> void:
	if mode != "curve":
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			var h1 := _to_screen(Vector2(c[0], c[1]))
			var h2 := _to_screen(Vector2(c[2], c[3]))
			var d1 := mb.position.distance_to(h1)
			var d2 := mb.position.distance_to(h2)
			_drag = -1
			if minf(d1, d2) < 14.0:
				_drag = 0 if d1 <= d2 else 1
			accept_event()
		elif _drag >= 0:
			_drag = -1
			committed.emit(c.duplicate())
			accept_event()
		queue_redraw()
	var mm := event as InputEventMouseMotion
	if mm != null and _drag >= 0:
		var p := _to_curve(mm.position)
		c[_drag * 2] = snappedf(p.x, 0.01)
		c[_drag * 2 + 1] = snappedf(p.y, 0.01)
		changed.emit(c.duplicate())
		accept_event()
		queue_redraw()
