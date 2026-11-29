## Bone properties as sliders: setup mode changes the setup pose (and length), animate mode writes
## a key at the current frame and marks keyed values. Saves screenshots when given a dir.
## <godot> --path app --script res://tests/bone_slider_test.gd [-- <out_dir>]
extends SceneTree


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _wheel(sl: HSlider, up: bool, shift: bool) -> void:
	var pos := sl.get_global_rect().get_center()
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	ev.pressed = true
	ev.shift_pressed = shift
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev)
	await process_frame


func _sliders(main) -> Array:
	return main.inspector.find_children("*", "HSlider", true, false)


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._open_example()
	var fails := 0
	var args := OS.get_cmdline_user_args()

	# --- setup mode
	main.select("bone", "arm_l")
	for i in 3:
		await process_frame
	var sl := _sliders(main)
	fails += _check(sl.size() == 6, "setup: 6 sliders (X, Y, 회전, 크기 X, 크기 Y, 길이) (%d)" % sl.size())
	var b: Dictionary = main.Chuckchu.find_bone(main.rig, "arm_l")
	var rot0: float = b["rot"]
	var hist: int = main.history.size()
	await _wheel(sl[2], true, false)
	await _wheel(sl[2], true, true)
	fails += _check(is_equal_approx(b["rot"], rot0 + 5.5), "setup: wheel on 회전 turns the bone (%.1f -> %.1f)" % [rot0, b["rot"]])
	sl[5].value = 20.0
	fails += _check(is_equal_approx(b["length"], 20.0), "setup: length slider sets the bone length")
	await create_timer(0.7).timeout
	fails += _check(main.history.size() == hist + 1, "setup: one undo step for the burst")
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("bone_setup.png"))
	main.undo()
	await process_frame
	b = main.Chuckchu.find_bone(main.rig, "arm_l")
	fails += _check(is_equal_approx(b["rot"], rot0), "setup: undo restores the rotation")

	# --- animate mode: a slider change keys the current frame
	main.set_mode("animate")
	main.set_animation("walk")
	main.set_frame(3)
	main.select("bone", "arm_l")
	for i in 3:
		await process_frame
	sl = _sliders(main)
	fails += _check(sl.size() == 5, "animate: 5 sliders (%d)" % sl.size())
	var anim: Dictionary = main.current_anim()
	var rot_track: Array = main.RigEdit.track(anim, "bone", "arm_l", "rot")
	fails += _check(main.Chuckchu.find_key(rot_track, main.key_time()) < 0, "animate: no rotation key at frame 3 yet")
	await _wheel(sl[2], false, true)
	fails += _check(main.Chuckchu.find_key(rot_track, main.key_time()) >= 0, "animate: wheel on 회전 adds a key at frame 3")
	main.inspector.rebuild()
	await process_frame
	sl = _sliders(main)
	var box: SpinBox = sl[2].get_parent().get_child(2)
	fails += _check(box.get_line_edit().theme_type_variation == "KeyedField", "animate: keyed value shows the key bar")
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("bone_animate.png"))
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
