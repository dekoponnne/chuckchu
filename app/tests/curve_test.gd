## Easing curves: bezier math, presets from the inspector and the timeline menu, dragging a curve
## handle, editing a value keeps the curve, curves survive save / open.
## <godot> --path app --script res://tests/curve_test.gd [-- <out_dir>]
extends SceneTree

const Chuckchu = preload("res://core/chuckchu.gd")
const RigEdit = preload("res://editor/rig_edit.gd")


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(main, bone: String, prop: String, f: int) -> Dictionary:
	var tr: Array = RigEdit.track(main.current_anim(), "bone", bone, prop)
	var i := Chuckchu.find_key(tr, f / main.fps())
	return tr[i] if i >= 0 else {}


func _initialize() -> void:
	var fails := 0
	# --- math
	fails += _check(absf(Chuckchu.bezier_ease(0.3, [0.33, 0.33, 0.67, 0.67]) - 0.3) < 0.01, "straight bezier = linear")
	fails += _check(Chuckchu.bezier_ease(0.5, [0.22, 0.61, 0.36, 1.0]) > 0.75, "ease-out is ahead at the middle (%.2f)" % Chuckchu.bezier_ease(0.5, [0.22, 0.61, 0.36, 1.0]))
	fails += _check(Chuckchu.bezier_ease(0.5, [0.55, 0.06, 0.68, 0.19]) < 0.25, "ease-in is behind at the middle")
	var peak := 0.0
	for i in 21:
		peak = maxf(peak, Chuckchu.bezier_ease(i / 20.0, [0.18, 0.89, 0.32, 1.28]))
	fails += _check(peak > 1.03, "back curve overshoots (%.2f)" % peak)
	var keys := [{"t": 0.0, "v": 0.0, "i": "curve", "c": [0.22, 0.61, 0.36, 1.0]}, {"t": 1.0, "v": 10.0, "i": "linear"}]
	fails += _check(Chuckchu.sample_keys(keys, 0.5, 0.0) > 7.5, "sampling follows the curve")
	var norm := Chuckchu.normalize({"bones": [{"name": "a"}], "animations": {"x": {"length": 1.0, "bones": {"a": {"rot": [
		{"t": 0.0, "v": 0.0, "i": "curve", "c": [0.1, 0.2, 0.3, 0.4]}, {"t": 0.5, "v": 1.0, "i": "curve"}]}}}}})
	var nk: Array = norm["animations"]["x"]["bones"]["a"]["rot"]
	fails += _check(nk[0]["i"] == "curve" and nk[0]["c"] == [0.1, 0.2, 0.3, 0.4] and nk[1]["i"] == "linear", "file loading keeps curves, a curve without points becomes linear")

	# --- app
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	main.set_mode("animate")
	main.set_animation("walk")
	main.set_frame(0)
	main.select("bone", "hip")
	await _frames(3)
	main.timeline.sel_keys = [{"type": "bone", "name": "hip", "frame": 0}]
	main.inspector.rebuild()
	await _frames(2)
	var eds: Array = main.inspector.find_children("*", "", true, false).filter(func(n): return n.get_script() == main.inspector.CurveEditor)
	fails += _check(eds.size() == 1, "inspector shows the curve editor for the key")
	var preset: Button = null
	for b in main.inspector.find_children("*", "Button", true, false):
		if b.text == "천천히 멈춤":
			preset = b
	preset.pressed.emit()
	await _frames(2)
	var k := _key(main, "hip", "pos", 0)
	fails += _check(k.get("i") == "curve" and k.get("c") == main.CURVE_PRESETS["ease_out"], "preset button sets an ease-out curve")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("curve_editor.png"))

	# drag the first handle
	var ed = main.inspector.find_children("*", "", true, false).filter(func(n): return n.get_script() == main.inspector.CurveEditor)[0]
	var hist: int = main.history.size()
	var h1: Vector2 = ed._to_screen(Vector2(ed.c[0], ed.c[1]))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = h1
	ed._gui_input(press)
	var mv := InputEventMouseMotion.new()
	mv.position = ed._to_screen(Vector2(0.9, 0.1))
	ed._gui_input(mv)
	var rel := press.duplicate()
	rel.pressed = false
	ed._gui_input(rel)
	k = _key(main, "hip", "pos", 0)
	fails += _check(is_equal_approx(k["c"][0], 0.9) and is_equal_approx(k["c"][1], 0.1), "dragging a handle reshapes the curve (%s)" % str(k["c"]))
	await create_timer(0.6).timeout
	fails += _check(main.history.size() == hist + 1, "one undo step for the drag")

	# editing a value on that key keeps its curve
	main.set_bone_values("hip", {"y": -3.0})
	k = _key(main, "hip", "pos", 0)
	fails += _check(k["i"] == "curve" and k.has("c"), "changing the value keeps the curve")

	# timeline menu on several keys
	main.timeline.sel_keys = [{"type": "bone", "name": "hip", "frame": 2}, {"type": "bone", "name": "hip", "frame": 4}]
	main.timeline._on_popup(11)
	fails += _check(_key(main, "hip", "pos", 2).get("c") == main.CURVE_PRESETS["ease_in"] and _key(main, "hip", "pos", 4).get("c") == main.CURVE_PRESETS["ease_in"], "menu: 천천히 시작 on 2 keys")
	fails += _check(main.timeline.key_color("curve") != main.timeline.key_color("linear"), "curve keys have their own colour")

	# save / open
	var path := OS.get_user_data_dir().path_join("curve_test/hero.chuckchu")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	main._write_project(path, false)
	main.open_path(path)
	main.set_mode("animate")
	main.set_animation("walk")
	k = _key(main, "hip", "pos", 2)
	fails += _check(k.get("i") == "curve" and k.get("c") == main.CURVE_PRESETS["ease_in"], "curves survive save and open")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
