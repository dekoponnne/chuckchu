## UI regression: real mouse clicks on outline items (crashed once because select() rebuilt the
## tree during Godot's mouse-selection handling). Run without --headless:
## <godot> --path app --script res://tests/click_test.gd
extends SceneTree


func _click(main, it: TreeItem, button: int) -> void:
	var r: Rect2 = main.tree.get_item_area_rect(it)
	var pos: Vector2 = main.tree.get_global_rect().position + r.get_center() - main.tree.get_scroll()
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		root.push_input(ev)
		await process_frame
	for i in 3:
		await process_frame


func _find(item: TreeItem, name: String) -> TreeItem:
	while item != null:
		if item.get_metadata(0)["name"] == name:
			return item
		item = item.get_next_visible()
	return null


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._open_example()
	for i in 3:
		await process_frame
	var fails := 0
	for n in ["hip", "chest", "body", "leg_l"]:
		var it := _find(main.tree.get_root().get_first_child(), n)
		await _click(main, it, MOUSE_BUTTON_LEFT)
		var ok: bool = main.sel_name == n
		print("  %s  left-click %s" % ["ok  " if ok else "FAIL", n])
		fails += 0 if ok else 1
	var it2 := _find(main.tree.get_root().get_first_child(), "hip")
	await _click(main, it2, MOUSE_BUTTON_RIGHT)
	var menu_ok: bool = main.color_menu.visible and main.sel_name == "hip"
	print("  %s  right-click hip opens colour menu" % ("ok  " if menu_ok else "FAIL"))
	fails += 0 if menu_ok else 1
	main.color_menu.hide()
	main._on_color_menu(4)
	await process_frame
	var col_ok: bool = main.Chuckchu.find_bone(main.rig, "hip").get("color", "") == main.Ui.ITEM_COLORS[3][1]
	print("  %s  colour applied" % ("ok  " if col_ok else "FAIL"))
	fails += 0 if col_ok else 1
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
