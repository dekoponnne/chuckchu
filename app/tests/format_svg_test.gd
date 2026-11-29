## Checks: .chuckchu save/open (old .pxb still opens), SVG parts (imported as 1x pixels, live
## reload when the SVG changes), and the part position/rotation/scale sliders.
## <godot> --path app --script res://tests/format_svg_test.gd [-- <out_dir>]
extends SceneTree

const SVG_A := """<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="8" fill="#E9A23B"/></svg>"""
const SVG_B := """<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><rect x="2" y="6" width="20" height="12" fill="#4A8FE0"/></svg>"""


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	var fails := 0
	var dir := OS.get_user_data_dir().path_join("format_svg_test")
	DirAccess.make_dir_recursive_absolute(dir)

	# --- example opens as .chuckchu; saving uses .chuckchu
	main._open_example()
	fails += _check(main.project_path.ends_with(".chuckchu") and main.rig["slots"].size() > 0, "example opens from hero.chuckchu")
	var path := dir.path_join("hero.chuckchu")
	fails += _check(main._write_project(path, false), "saved as .chuckchu")
	# old extension: same content under .pxb still opens
	var old := dir.path_join("old_hero.pxb")
	DirAccess.copy_absolute(path, old)
	DirAccess.make_dir_recursive_absolute(dir.path_join("images"))
	main.open_path(old)
	fails += _check(main.project_path == old and main.rig["slots"].size() > 0, "older .pxb file still opens")
	fails += _check(main.is_project_file("a.chuckchu") and main.is_project_file("b.PXB") and not main.is_project_file("c.png"), "both extensions recognised")

	# --- SVG part
	var svg := dir.path_join("badge.svg")
	var f := FileAccess.open(svg, FileAccess.WRITE)
	f.store_string(SVG_A)
	f.close()
	main.import_images([svg], "")
	for i in 3:
		await process_frame
	var img: Image = main.images.get("badge")
	fails += _check(img != null and img.get_width() >= 15 and img.get_width() <= 18, "SVG imported as pixels (%s)" % [str(img.get_size()) if img else "none"])
	var px_before: Color = img.get_pixel(img.get_width() / 2, img.get_height() / 2) if img else Color()
	# change the SVG on disk -> live reload picks it up
	await create_timer(1.1).timeout
	f = FileAccess.open(svg, FileAccess.WRITE)
	f.store_string(SVG_B)
	f.close()
	main.check_sources()
	for i in 3:
		await process_frame
	var img2: Image = main.images.get("badge")
	var px_after: Color = img2.get_pixel(img2.get_width() / 2, img2.get_height() / 2) if img2 else Color()
	fails += _check(img2 != null and img2.get_width() >= 19 and px_after.b > px_before.b, "editing the SVG updates the part (%s)" % [str(img2.get_size()) if img2 else "none"])

	# --- part sliders
	main.set_mode("setup")
	main.select("slot", "badge")
	for i in 3:
		await process_frame
	var sliders: Array = main.inspector.find_children("*", "HSlider", true, false)
	fails += _check(sliders.size() == 5, "5 sliders for a part (%d)" % sliders.size())
	if sliders.size() == 5:
		var a: Dictionary = main.active_attachment(main.selected_slot())
		var x0: float = a["x"]
		var pos: Vector2 = sliders[0].get_global_rect().get_center()
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.shift_pressed = true
		ev.position = pos
		ev.global_position = pos
		root.push_input(ev)
		await process_frame
		fails += _check(is_equal_approx(a["x"], x0 + 5.0), "Shift+wheel on X moves the part 5 px (%.1f -> %.1f)" % [x0, a["x"]])
		sliders[2].value = 90.0
		fails += _check(is_equal_approx(a["rot"], 90.0), "rotation slider sets 90°")
		var box: SpinBox = sliders[3].get_parent().get_child(2)
		box.value = 7.0
		fails += _check(is_equal_approx(a["sx"], 7.0), "number box goes past the slider end (scale 7)")
		var args := OS.get_cmdline_user_args()
		if args.size() > 0:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[0].path_join("part_sliders.png"))
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
