## 격자 chip right-click: menu with X·Y 축선 and 빛 아이콘, toggles them (light icon always shown in
## 빛 mode, and can't be grabbed while hidden).
## <godot> --path app --script res://tests/view_options_test.gd [-- <out_dir>]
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
	await _frames(2)
	var fails := 0
	var args := OS.get_cmdline_user_args()
	var chip: Button = main.grid_chip
	var p := chip.get_global_rect().get_center()
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = pressed
		ev.position = p
		ev.global_position = p
		root.push_input(ev)
		await process_frame
	await _frames(2)
	var m: PopupMenu = main.grid_menu
	fails += _check(m.visible and m.item_count == 2 and m.is_item_checked(0) and m.is_item_checked(1), "right-click on 격자 opens the menu (both on)")
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("grid_menu.png"))
	m.hide()
	main._on_grid_menu(0)
	fails += _check(not main.show_axis, "X·Y 축선 off")
	main._on_grid_menu(1)
	fails += _check(not main.show_light_icon, "빛 아이콘 off")
	chip.button_pressed = false
	await _frames(2)
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("grid_all_off.png"))

	# the light gizmo: hidden outside 빛 mode, always shown in it
	main.lighting.cfg()["enabled"] = true
	main.lighting.preview = true
	var active: bool = main.lighting.active()
	main.set_mode("setup")
	fails += _check(active and not main.overlay.light_icon_shown(), "light icon hidden in 조립 while the light is on")
	fails += _check(not main.overlay._light_hit(main.lighting.light_pos()), "hidden light can't be grabbed")
	main.set_mode("light")
	fails += _check(main.overlay.light_icon_shown() == main.lighting.active(), "빛 mode still shows it")
	main._on_grid_menu(0)
	main._on_grid_menu(1)
	fails += _check(main.show_axis and main.show_light_icon, "both back on")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
