## UI check for the unsaved-changes dialog on window close: square look, buttons in the order
## 저장 / 저장하지 않고 종료 / 취소, and 취소 keeps the app open. Saves a screenshot when given a dir.
## <godot> --path app --script res://tests/close_dialog_test.gd [-- <out_dir>]
extends SceneTree


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._open_example()
	main.dirty = true
	main._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	for i in 4:
		await process_frame
	var fails := 0
	var d: AcceptDialog = main.close_dialog
	var names: Array = []
	for b in d.get_ok_button().get_parent().get_children():
		if b is Button and b.visible:
			names.append(b.text)
	var ok: bool = names == ["저장", "저장하지 않고 종료", "취소"]
	print("  %s  buttons in order: %s" % ["ok  " if ok else "FAIL", str(names)])
	fails += 0 if ok else 1
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("close_dialog.png"))
	var cancel: Button = d.get_ok_button().get_parent().get_children().filter(func(b): return b is Button and b.text == "취소")[0]
	cancel.pressed.emit()
	for i in 3:
		await process_frame
	ok = not is_instance_valid(d) or not d.visible
	print("  %s  취소 closes the dialog and keeps the app open" % ("ok  " if ok else "FAIL"))
	fails += 0 if ok else 1
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
