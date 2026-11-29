## Unity-style fine values: sliders and number boxes keep 0.01 so small drags show decimals,
## dragging the label nudges the value, the wheel and the box arrows still use the coarse step.
## <godot> --path app --script res://tests/fine_value_test.gd [-- <out_dir>]
extends SceneTree


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	main.select("bone", "arm_l")
	await _frames(3)
	var fails := 0
	var sliders: Array = main.inspector.find_children("*", "HSlider", true, false)
	var rot_sl: HSlider = sliders[2]
	var row: HBoxContainer = rot_sl.get_parent()
	var label: Label = row.get_child(0)
	var box: SpinBox = row.get_child(2)
	var b: Dictionary = main.Chuckchu.find_bone(main.rig, "arm_l")

	rot_sl.value = 12.345
	await process_frame
	fails += _check(is_equal_approx(b["rot"], 12.35), "slider keeps decimals (rot %.3f)" % b["rot"])
	fails += _check(box.get_line_edit().text == "12.35", "number box shows them (%s)" % box.get_line_edit().text)

	var before: float = b["rot"]
	var mm := InputEventMouseMotion.new()
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	mm.relative = Vector2(3, 0)
	label.gui_input.emit(mm)
	await process_frame
	fails += _check(is_equal_approx(b["rot"], before + 0.3), "dragging the label 3px nudges +0.3 (%.2f -> %.2f)" % [before, b["rot"]])
	mm.alt_pressed = true
	label.gui_input.emit(mm)
	await process_frame
	fails += _check(is_equal_approx(b["rot"], before + 0.33), "Alt: finer (+0.03)")
	fails += _check(label.mouse_default_cursor_shape == Control.CURSOR_HSIZE, "label shows the ↔ cursor")
	fails += _check(is_equal_approx(box.custom_arrow_step, 0.5), "box arrows still step 0.5")

	var x_sl: HSlider = sliders[0]
	var x0: float = b["x"]
	var pos := x_sl.get_global_rect().get_center()
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	ev.pressed = true
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev)
	await process_frame
	fails += _check(is_equal_approx(b["x"], x0 + 0.5), "wheel still steps 0.5")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("fine_values.png"))
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
