## UI check for the eye (show/hide) buttons in the 구성 list: real clicks on the buttons, canvas
## nodes hidden, parts under a hidden bone hidden too, saved and restored, export unaffected.
## <godot> --path app --script res://tests/eye_test.gd [-- <out_dir>]
extends SceneTree


func _find(main, name: String, type: String) -> TreeItem:
	var it: TreeItem = main.tree.get_root().get_first_child()
	while it != null:
		var md: Dictionary = it.get_metadata(0)
		if md["name"] == name and md["type"] == type:
			return it
		it = it.get_next_visible()
	return null


func _click_eye(main, it: TreeItem, button: int = 0) -> void:
	var r: Rect2 = main.tree.get_item_area_rect(it, 0, button)
	var pos: Vector2 = main.tree.get_global_rect().position + r.get_center() - main.tree.get_scroll()
	# Tree checks a button press against the real OS cursor, so the cursor is moved there briefly.
	Input.warp_mouse(pos)
	await process_frame
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	root.push_input(mv)
	await process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		root.push_input(ev)
		await process_frame
	for i in 3:
		await process_frame


func _shown(main, slot: String) -> bool:
	for an in main.builder.att_nodes[slot]:
		if main.builder.att_nodes[slot][an].visible:
			return true
	return false


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._open_example()
	for i in 3:
		await process_frame
	var fails := 0
	var sel_before: String = main.sel_name
	await _click_eye(main, _find(main, "body", "slot"))
	fails += _check(main.is_hidden("slot", "body") and not _shown(main, "body"), "eye on 'body' hides it on the canvas")
	fails += _check(main.sel_name == sel_before, "eye click does not change the selection")
	await _click_eye(main, _find(main, "leg_l", "bone"))
	fails += _check(not _shown(main, "thigh_l") and not _shown(main, "shin_l") and _shown(main, "thigh_r"),
		"eye on bone 'leg_l' hides thigh_l and shin_l only")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("eye.png"))
	# save, reopen: hidden list comes back; the rig itself (history, export) never holds it
	var dir := OS.get_user_data_dir().path_join("eye_test")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("eye.chuckchu")
	fails += _check(main._write_project(path, false), "saved")
	fails += _check(not main.rig.has("hidden"), "hidden flags stay out of the rig / undo history")
	main.hidden_items.clear()
	main.open_path(path)
	for i in 3:
		await process_frame
	fails += _check(main.is_hidden("slot", "body") and main.is_hidden("bone", "leg_l") and not _shown(main, "body"), "restored after reopening")
	await _click_eye(main, _find(main, "body", "slot"))
	fails += _check(not main.is_hidden("slot", "body") and _shown(main, "body"), "second click shows it again")
	# lock button (second button): locked items are skipped by canvas clicks in setup mode
	var wp: Vector2 = (main.builder.att_nodes["body"].values()[0] as Node2D).global_position
	var before: Dictionary = main.overlay._hit_test(wp)
	await _click_eye(main, _find(main, "root", "bone"), 1)
	fails += _check(main.is_locked("bone", "root") and main.is_locked("slot", "body"), "lock on 'root' locks everything under it")
	var after: Dictionary = main.overlay._hit_test(wp)
	fails += _check(not before.is_empty() and after.is_empty(), "locked items ignore canvas clicks (was %s)" % str(before))
	main.mode = "animate"
	fails += _check(not main.overlay._hit_test(wp).is_empty(), "locks do not apply in animate mode")
	main.mode = "setup"
	fails += _check(main._write_project(path, false), "saved with locks")
	main.locked_items.clear()
	main.open_path(path)
	for i in 3:
		await process_frame
	fails += _check(main.is_locked("bone", "root") and not main.rig.has("locked"), "locks restored, kept out of the rig")
	await _click_eye(main, _find(main, "root", "bone"), 1)
	fails += _check(not main.is_locked("slot", "body"), "second lock click unlocks")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
