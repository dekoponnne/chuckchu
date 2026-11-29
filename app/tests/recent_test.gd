## Recent files: opening/saving adds to the list (newest first, no duplicates), missing files are
## hidden, the start card shows the list and a click opens the file, 파일 > 최근 파일 is filled.
## The user's real list is backed up and restored. Saves a start-screen screenshot when given a dir.
## <godot> --path app --script res://tests/recent_test.gd [-- <out_dir>]
extends SceneTree


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _initialize() -> void:
	var Ui = load("res://editor/ui_theme.gd")
	var cf := ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	var saved: Array = cf.get_value("recent", "files", [])
	cf.set_value("recent", "files", [])
	cf.save(Ui.SETTINGS_PATH)

	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._no_recent = false
	var fails := 0
	var dir := OS.get_user_data_dir().path_join("recent_test")
	DirAccess.make_dir_recursive_absolute(dir)

	fails += _check(main.recent_files().is_empty() and main.recent_box.get_child_count() == 1, "empty list shows a note")
	main._open_example()
	var example: String = main.project_path
	var a := dir.path_join("a.chuckchu")
	var b := dir.path_join("b.chuckchu")
	main._save_as_done(a)
	main._save_as_done(b)
	main.open_path(a)
	var files: Array = main.recent_files()
	fails += _check(files.size() == 3 and files[0].ends_with("a.chuckchu") and files[1].ends_with("b.chuckchu"), "newest first, no duplicates: %s" % str(files.map(func(f): return f.get_file())))
	DirAccess.remove_absolute(b)
	files = main.recent_files()
	fails += _check(files.size() == 2 and not files.any(func(f): return f.ends_with("b.chuckchu")), "deleted file is hidden")

	main.new_project()
	main._refresh_recent()
	for i in 3:
		await process_frame
	fails += _check(main.recent_box.get_child_count() == 2 and main.empty_hint.visible, "start card lists 2 files")
	main._refresh_recent()
	fails += _check(main.recent_menu.item_count == 2, "파일 > 최근 파일 has 2 entries")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("recent_start.png"))
	var row: Button = main.recent_box.get_child(1)
	row.pressed.emit()
	for i in 2:
		await process_frame
	fails += _check(main.project_path.simplify_path() == example.simplify_path(), "clicking a row opens it (%s)" % main.project_path.get_file())

	cf = ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	cf.set_value("recent", "files", saved)
	cf.save(Ui.SETTINGS_PATH)
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
