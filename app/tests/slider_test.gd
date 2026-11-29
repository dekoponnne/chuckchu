## UI check for the light panel sliders: mouse wheel changes the value, the number box follows,
## and a burst of changes becomes one undo step. Saves a screenshot of the panel when given a dir.
## <godot> --path app --script res://tests/slider_test.gd [-- <out_dir>]
extends SceneTree


func _wheel(pos: Vector2, up: bool, shift: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	ev.pressed = true
	ev.shift_pressed = shift
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev)
	await process_frame
	await process_frame


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._open_example()
	main.lighting.cfg()["enabled"] = true
	main.lighting.regen_all()
	main.set_mode("light")
	main.select("", "")
	for i in 4:
		await process_frame
	var sliders: Array = main.inspector.find_children("*", "HSlider", true, false)
	var fails := 0
	var ok: bool = sliders.size() == 5
	print("  %s  5 sliders in light panel (%d)" % ["ok  " if ok else "FAIL", sliders.size()])
	fails += 0 if ok else 1
	var sl: HSlider = sliders[0]
	var l: Dictionary = main.lighting.cfg()["light"]
	var before: float = l["power"]
	var hist: int = main.history.size()
	var pos := sl.get_global_rect().get_center()
	await _wheel(pos, true, false)
	await _wheel(pos, true, false)
	await _wheel(pos, true, true)
	ok = is_equal_approx(l["power"], before + 1.2)
	print("  %s  wheel up x2 + shift-wheel: %.2f -> %.2f" % ["ok  " if ok else "FAIL", before, l["power"]])
	fails += 0 if ok else 1
	var box: SpinBox = sl.get_parent().get_child(2)
	ok = is_equal_approx(box.value, l["power"])
	print("  %s  number box follows (%.2f)" % ["ok  " if ok else "FAIL", box.value])
	fails += 0 if ok else 1
	await create_timer(0.7).timeout
	ok = main.history.size() == hist + 1
	print("  %s  one undo step for the burst (%d -> %d)" % ["ok  " if ok else "FAIL", hist, main.history.size()])
	fails += 0 if ok else 1
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("slider_panel.png"))
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
