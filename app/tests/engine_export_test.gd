## Export into a Unity / Godot project: the project root is found from a folder inside it, the
## importer is installed (Godot: plugin switched on without touching other plugins), the character
## lands in Assets/Characters/<name>/ or characters/<name>/. Leaves the projects in
## user://engine_export_test for a real Godot import check.
## <godot> --path app --script res://tests/engine_export_test.gd [-- <out_dir>]
extends SceneTree


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _rm(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_rm(dir.path_join(d))
	DirAccess.remove_absolute(dir)


func _initialize() -> void:
	var EE = load("res://editor/engine_export.gd")
	var base := OS.get_user_data_dir().path_join("engine_export_test")
	_rm(base)
	var unity := base.path_join("MyUnityGame")
	DirAccess.make_dir_recursive_absolute(unity.path_join("Assets/Art/Chars"))
	DirAccess.make_dir_recursive_absolute(unity.path_join("ProjectSettings"))
	var godot := base.path_join("MyGodotGame")
	_write(godot.path_join("project.godot"), 'config_version=5\n\n[application]\n\nconfig/name="MyGodotGame"\n\n[editor_plugins]\n\nenabled=PackedStringArray("res://addons/other/plugin.cfg")\n\n[rendering]\n\ntextures/canvas_textures/default_texture_filter=0\n')
	DirAccess.make_dir_recursive_absolute(godot.path_join("scenes/level1"))
	var godot2 := base.path_join("PlainGodot")
	_write(godot2.path_join("project.godot"), 'config_version=5\n\n[application]\n\nconfig/name="PlainGodot"\n')

	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	var fails := 0
	var name: String = main.export_name()

	# --- root finding
	fails += _check(EE.find_root("unity", unity.path_join("Assets/Art/Chars")) == unity, "Unity root found from Assets/Art/Chars")
	fails += _check(EE.find_root("godot", godot.path_join("scenes/level1")) == godot, "Godot root found from scenes/level1")
	fails += _check(EE.find_root("unity", godot) == "" and EE.find_root("godot", unity) == "", "wrong engine is not found")

	# --- Unity
	var err: String = main.export_to_engine("unity", unity.path_join("Assets/Art/Chars"))
	fails += _check(err == "", "Unity export ok %s" % err)
	var cs := unity.path_join("Assets/Chuckchu/Editor/ChuckchuImporter.cs")
	var cs_src := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../importers/unity/Chuckchu/Editor/ChuckchuImporter.cs"))
	fails += _check(FileAccess.get_file_as_string(cs) == cs_src and FileAccess.file_exists(unity.path_join("Assets/Chuckchu/Editor/ChuckchuJson.cs")), "Unity importer installed (same as importers/unity)")
	var uchar := unity.path_join("Assets/Characters/%s/%s.chuckchu" % [name, name])
	fails += _check(FileAccess.file_exists(uchar) and DirAccess.get_files_at(uchar.get_base_dir().path_join("images")).size() > 0, "character + images in Assets/Characters/%s/" % name)

	# --- Godot
	err = main.export_to_engine("godot", godot.path_join("scenes/level1"))
	fails += _check(err == "", "Godot export ok %s" % err)
	fails += _check(FileAccess.file_exists(godot.path_join("addons/chuckchu/chuckchu_import.gd")) and FileAccess.file_exists(godot.path_join("addons/chuckchu/plugin.cfg")), "Godot addon installed")
	var pg := FileAccess.get_file_as_string(godot.path_join("project.godot"))
	fails += _check(pg.contains('enabled=PackedStringArray("res://addons/other/plugin.cfg", "res://addons/chuckchu/plugin.cfg")'), "plugin switched on, other plugin kept")
	fails += _check(pg.contains("default_texture_filter=0") and pg.contains('config/name="MyGodotGame"'), "rest of project.godot untouched")
	main.export_to_engine("godot", godot)
	pg = FileAccess.get_file_as_string(godot.path_join("project.godot"))
	fails += _check(pg.count("res://addons/chuckchu/plugin.cfg") == 1, "exporting again does not add the plugin twice")
	fails += _check(FileAccess.file_exists(godot.path_join("characters/%s/%s.chuckchu" % [name, name])), "character in characters/%s/" % name)
	main.export_to_engine("godot", godot2)
	pg = FileAccess.get_file_as_string(godot2.path_join("project.godot"))
	fails += _check(pg.contains('[editor_plugins]\n\nenabled=PackedStringArray("res://addons/chuckchu/plugin.cfg")'), "project without plugins gets an [editor_plugins] section")

	# --- projects with the importer from before the rename (addons/pixelbone, Assets/PixelBone)
	var godot3 := base.path_join("OldGodot")
	_write(godot3.path_join("project.godot"), 'config_version=5\n\n[editor_plugins]\n\nenabled=PackedStringArray("res://addons/pixelbone/plugin.cfg", "res://addons/other/plugin.cfg")\n')
	_write(godot3.path_join("addons/pixelbone/pxb.gd.uid"), "uid://old\n")
	_write(godot3.path_join("addons/pixelbone/plugin.cfg"), "old\n")
	_write(godot3.path_join("addons/pixelbone/pxb.gd"), "old\n")
	main.export_to_engine("godot", godot3)
	pg = FileAccess.get_file_as_string(godot3.path_join("project.godot"))
	fails += _check(not DirAccess.dir_exists_absolute(godot3.path_join("addons/pixelbone")) and FileAccess.get_file_as_string(godot3.path_join("addons/chuckchu/chuckchu.gd.uid")) == "uid://old\n"
		and not FileAccess.file_exists(godot3.path_join("addons/chuckchu/pxb.gd")) and not FileAccess.file_exists(godot3.path_join("addons/chuckchu/pxb.gd.uid")),
		"old Godot addon moved to addons/chuckchu, pxb.gd replaced (uid kept as chuckchu.gd.uid)")
	fails += _check(pg.contains('enabled=PackedStringArray("res://addons/chuckchu/plugin.cfg", "res://addons/other/plugin.cfg")') and not pg.contains("pixelbone"),
		"old plugin entry renamed, not doubled: %s" % pg.strip_edges().get_slice("\n", 4))
	var unity2 := base.path_join("OldUnity")
	DirAccess.make_dir_recursive_absolute(unity2.path_join("ProjectSettings"))
	_write(unity2.path_join("Assets/PixelBone/Editor/PxbImporter.cs.meta"), "guid: keepme\n")
	_write(unity2.path_join("Assets/PixelBone/Editor/PxbImporter.cs"), "// old\n")
	_write(unity2.path_join("Assets/PixelBone.meta"), "guid: folder\n")
	main.export_to_engine("unity", unity2)
	fails += _check(not DirAccess.dir_exists_absolute(unity2.path_join("Assets/PixelBone"))
		and FileAccess.get_file_as_string(unity2.path_join("Assets/Chuckchu/Editor/ChuckchuImporter.cs.meta")) == "guid: keepme\n"
		and not FileAccess.file_exists(unity2.path_join("Assets/Chuckchu/Editor/PxbImporter.cs"))
		and FileAccess.file_exists(unity2.path_join("Assets/Chuckchu.meta")), "old Unity folder moved to Assets/Chuckchu (.meta GUIDs kept)")

	err = main.export_to_engine("unity", base)
	fails += _check(err != "" and not FileAccess.file_exists(base.path_join("Assets")), "a non-project folder gives a message and writes nothing")

	# --- dialog
	main._ask_engine_export()
	await _frames(2)
	var d: AcceptDialog = main.export_dialog
	var edits: Array = d.find_children("*", "LineEdit", true, false)
	var le: LineEdit = edits[0]
	le.text = unity.path_join("Assets")
	le.text_changed.emit(le.text)
	await _frames(1)
	var labels: Array = d.find_children("*", "Label", true, false).filter(func(l): return l.text.contains("캐릭터 →"))
	fails += _check(labels.size() == 1 and not d.get_ok_button().disabled, "dialog finds the project and shows where things go")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("engine_export.png"))
	le.text = base
	le.text_changed.emit(le.text)
	await _frames(1)
	fails += _check(d.get_ok_button().disabled, "export button off when no project is found")
	d.hide()
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
