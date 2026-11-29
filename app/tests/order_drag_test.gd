## UI check for the 그리기 순서 list: drag a row with the mouse, the gap opens, drop reorders,
## undo restores. Saves a mid-drag screenshot when given a dir.
## <godot> --path app --script res://tests/order_drag_test.gd [-- <out_dir>]
extends SceneTree


func _mouse(main, local: Vector2, pressed = null) -> void:
	var pos: Vector2 = main.order_list.get_global_rect().position + local
	var ev: InputEvent
	if pressed == null:
		ev = InputEventMouseMotion.new()
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev)
	await process_frame


func _order(main) -> Array:
	var out: Array = []
	for i in range(main.rig["slots"].size() - 1, -1, -1):
		out.append(main.rig["slots"][i]["name"])
	return out


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._open_example()
	main._set_left_tab("order")
	for i in 4:
		await process_frame
	var fails := 0
	var before := _order(main)
	var h: float = main.order_list.ROW_H
	var last := before.size() - 1
	var moved: String = before[last]
	var x := 60.0
	# press on the bottom row, drag up to the top in small steps
	await _mouse(main, Vector2(x, last * h + h * 0.5), true)
	var y := last * h + h * 0.5
	while y > h * 0.4:
		y -= 6.0
		await _mouse(main, Vector2(x, y))
	for i in 8:
		await process_frame
	var ok: bool = main.order_list._drag and main.order_list._target == 0
	print("  %s  dragging, gap at the top (target %d)" % ["ok  " if ok else "FAIL", main.order_list._target])
	fails += 0 if ok else 1
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("order_drag.png"))
	await _mouse(main, Vector2(x, y), false)
	for i in 4:
		await process_frame
	var after := _order(main)
	ok = after[0] == moved and after.size() == before.size()
	print("  %s  dropped '%s' at the front: %s" % ["ok  " if ok else "FAIL", moved, str(after.slice(0, 3))])
	fails += 0 if ok else 1
	var expect := before.duplicate()
	expect.remove_at(last)
	expect.insert(0, moved)
	ok = after == expect
	print("  %s  others keep their order" % ("ok  " if ok else "FAIL"))
	fails += 0 if ok else 1
	main.undo()
	await process_frame
	ok = _order(main) == before
	print("  %s  undo restores the order" % ("ok  " if ok else "FAIL"))
	fails += 0 if ok else 1
	# a plain click (no drag) only selects
	await _mouse(main, Vector2(x, h * 2.5), true)
	await _mouse(main, Vector2(x, h * 2.5), false)
	await process_frame
	ok = _order(main) == before and main.sel_name == before[2]
	print("  %s  click selects without moving (%s)" % ["ok  " if ok else "FAIL", main.sel_name])
	fails += 0 if ok else 1
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
