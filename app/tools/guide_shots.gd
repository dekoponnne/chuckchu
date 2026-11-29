## Screenshots for docs/guide.html. Uses the example character and the current theme.
## The user's recent-file list and view settings are backed up and restored.
## <godot> --path app --script res://tools/guide_shots.gd -- <out_dir>
extends SceneTree

var main
var out := ""


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String, crop := Rect2i()) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if crop.size.x > 0:
		img = img.get_region(crop)
	img.save_png(out.path_join(name))
	print("saved ", name, " ", img.get_size())


func _click(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		root.push_input(ev)
		await process_frame


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var Ui = load("res://editor/ui_theme.gd")
	var cf := ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	var saved := {}
	for k in [["recent", "files"], ["ui", "outline_preview"], ["view", "axis"], ["view", "light_icon"], ["export", "engine"], ["export", "unity_root"]]:
		saved[k] = cf.get_value(k[0], k[1], null)
	var base := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	cf.set_value("recent", "files", [base.path_join("build/goma.chuckchu"), base.path_join("samples/hero/hero.chuckchu")])
	cf.set_value("ui", "outline_preview", false)
	cf.save(Ui.SETTINGS_PATH)

	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(4)
	await _shot("01_empty.png")

	main._open_example()
	main.fit_view()
	await _frames(2)

	# ---- outline: right-click menu, then the preview thumbnails
	main.select("bone", "arm_l")
	await _frames(2)
	var it: TreeItem = main._tree_item_of("bone", "arm_l")
	var r: Rect2 = main.tree.get_item_area_rect(it)
	await _click(main.tree.get_global_transform() * (r.position + Vector2(60, r.size.y * 0.5)), MOUSE_BUTTON_RIGHT)
	await _shot("outline_menu.png", Rect2i(44, 76, 300, 480))
	main.color_menu.hide()
	main.set_tree_preview(true)
	await _shot("outline_preview.png", Rect2i(44, 44, 222, 640))
	main.set_tree_preview(false)

	# ---- 흔들림 settings on a bone
	main.select("bone", "arm_l")
	main.set_bone_jiggle("arm_l", true)
	await _frames(2)
	var jcb: Array = main.inspector.find_children("*", "CheckBox", true, false).filter(func(c): return c.text == "흔들림 켜기")
	var jtop := int(jcb[0].get_global_rect().position.y) - 40 if jcb.size() > 0 else 380
	await _shot("jiggle.png", Rect2i(1306, jtop, 294, 300))
	main.set_bone_jiggle("arm_l", false)

	# ---- 격자 right-click menu
	await _click(main.grid_chip.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
	await _shot("grid_menu.png", Rect2i(266, 44, 420, 100))
	main.grid_menu.hide()

	# ---- animate: whole screen, then curves / rows / draw order
	main.set_mode("animate")
	main.set_animation("walk")
	main.set_frame(3)
	main.select("bone", "arm_l")
	await _shot("04_animate.png")

	main.set_frame(3)
	main.key_draw_order("head", main.rig["slots"].size() - 1)
	main.select("bone", "hip")
	for kv in [[0, 1.0, 1.0], [4, 0.92, 1.08], [8, 1.0, 1.0]]:  # a squash to show the X / Y rows
		main.set_frame(kv[0])
		main.set_bone_values("hip", {"sx": kv[1], "sy": kv[2]})
	main.set_scale_split("hip", true)
	main.set_frame(2)
	main.set_bone_values("hip", {"sx": 1.05})
	main.set_frame(0)
	main.timeline.sel_keys = [{"type": "bone", "name": "hip", "frame": 0, "prop": "scale_y"}]
	main.keys_set_interp(main.timeline.sel_keys, "curve", main.CURVE_PRESETS["ease_out"])
	main.timeline.sel_keys = [{"type": "bone", "name": "hip", "frame": 0, "prop": "pos"}]
	main.keys_set_interp(main.timeline.sel_keys, "curve", main.CURVE_PRESETS["ease_out"])
	main.inspector.rebuild()
	await _shot("curve_editor.png", Rect2i(1306, 540, 294, 370))
	await _shot("timeline_rows.png", Rect2i(266, 712, 640, 200))
	main._set_left_tab("order")
	main.set_frame(3)
	await _frames(60)  # let the list finish sliding
	await _shot("order_anim.png", Rect2i(44, 44, 222, 330))
	main._set_left_tab("tree")

	# ---- export dialog
	main.set_mode("setup")
	var proj := "C:/dev/MyGame"  # temporary, removed below
	DirAccess.make_dir_recursive_absolute(proj.path_join("Assets"))
	DirAccess.make_dir_recursive_absolute(proj.path_join("ProjectSettings"))
	cf = ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	cf.set_value("export", "engine", "unity")
	cf.set_value("export", "unity_root", proj)
	cf.save(Ui.SETTINGS_PATH)
	main._ask_engine_export()
	await _frames(4)
	var d: Window = main.export_dialog
	await _shot("export.png", Rect2i(d.position.x - 4, d.position.y - 34, d.size.x + 8, d.size.y + 38))
	d.hide()
	for sub in ["Assets", "ProjectSettings", ""]:
		DirAccess.remove_absolute(proj.path_join(sub))

	cf = ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	for k in saved:
		if saved[k] == null:
			if cf.has_section_key(k[0], k[1]):
				cf.erase_section_key(k[0], k[1])
		else:
			cf.set_value(k[0], k[1], saved[k])
	cf.save(Ui.SETTINGS_PATH)
	main.dirty = false
	quit()
