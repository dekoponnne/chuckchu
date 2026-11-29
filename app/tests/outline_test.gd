## Outline: right-click menu (rename / delete / colours), inline rename, delete in any mode,
## dragging to move a bone or image under another bone (or out to the top level).
## <godot> --path app --script res://tests/outline_test.gd [-- <out_dir>]
extends SceneTree


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _row_pos(main, type: String, item: String, frac: float) -> Vector2:
	var it: TreeItem = main._tree_item_of(type, item)
	var r: Rect2 = main.tree.get_item_area_rect(it)
	r.position -= main.tree.get_scroll()
	return Vector2(r.position.x + 40, r.position.y + r.size.y * frac)


func _right_click(main, type: String, item: String) -> void:
	var p: Vector2 = main.tree.get_global_transform() * _row_pos(main, type, item, 0.5)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = pressed
		ev.position = p
		ev.global_position = p
		root.push_input(ev)
		await process_frame


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	await _frames(3)
	var fails := 0
	var args := OS.get_cmdline_user_args()
	var rig: Dictionary = main.rig
	var Chuckchu = main.Chuckchu

	# --- right-click menu
	await _right_click(main, "bone", "arm_l")
	await _frames(2)
	var cm: PopupMenu = main.color_menu
	fails += _check(cm.visible and cm.get_item_text(0) == "이름 바꾸기" and cm.get_item_text(1) == "지우기", "right-click menu: 이름 바꾸기, 지우기, colours")
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("outline_menu.png"))
	cm.hide()

	# --- rename from the menu: the row becomes an edit field
	main._on_color_menu(main.MENU_RENAME)
	await _frames(3)
	var it: TreeItem = main.tree.get_selected()
	fails += _check(it != null and it.is_editable(0) and it.get_text(0) == "arm_l", "rename opens an edit field on the row")
	# type into the tree's own edit field and press Enter
	var edits: Array = main.tree.find_children("*", "LineEdit", true, false)
	var le: LineEdit = null
	for e in edits:
		if e.is_visible_in_tree():
			le = e
	fails += _check(le != null, "edit field is visible")
	if le != null:
		le.text = "팔_왼"
		le.text_submitted.emit(le.text)
	await _frames(3)
	fails += _check(not Chuckchu.find_bone(rig, "팔_왼").is_empty() and Chuckchu.find_bone(rig, "arm_l").is_empty() and main.sel_name == "팔_왼", "bone renamed to 팔_왼")
	var walk: Dictionary = rig["animations"]["walk"]
	fails += _check(walk["bones"].has("팔_왼"), "animation keys follow the new name")
	main.rename_item("slot", "head", "머리")
	fails += _check(not Chuckchu.find_slot(rig, "머리").is_empty(), "image renamed")
	var bone_it: TreeItem = main._tree_item_of("bone", "chest")
	var slot_it: TreeItem = main._tree_item_of("slot", "머리")
	fails += _check(bone_it.get_custom_color(0) != slot_it.get_custom_color(0), "bones and images use different text colours")

	# --- drag: drop rules
	var md := {"type": "bone", "name": "팔_왼"}
	var hip_parent = main.tree_drop_parent(md, _row_pos(main, "bone", "hip", 0.5))
	fails += _check(hip_parent == "hip", "drop on hip -> inside hip")
	var self_drop = main.tree_drop_parent({"type": "bone", "name": "hip"}, _row_pos(main, "bone", "팔_왼", 0.5))
	fails += _check(self_drop == null, "can't drop a bone into its own child")
	var below = main.tree_drop_parent(md, Vector2(40, main.tree.size.y - 4))
	fails += _check(below == "", "drop on empty space -> top level")
	var slot_root = main.tree_drop_parent({"type": "slot", "name": "머리"}, Vector2(40, main.tree.size.y - 4))
	fails += _check(slot_root == null, "an image can't go to the top level")

	# --- drag: real move keeps the screen position
	var g0: Transform2D = Chuckchu.compute_globals(rig)["팔_왼"]
	var hist: int = main.history.size()
	main.move_in_outline("bone", "팔_왼", "")
	fails += _check(Chuckchu.find_bone(rig, "팔_왼")["parent"] == "", "bone moved out to the top level")
	var g1: Transform2D = Chuckchu.compute_globals(rig)["팔_왼"]
	fails += _check(g0.origin.distance_to(g1.origin) < 0.01, "it stays where it was on screen")
	main.move_in_outline("bone", "팔_왼", "hip")
	fails += _check(Chuckchu.find_bone(rig, "팔_왼")["parent"] == "hip", "moved back inside hip")
	main.move_in_outline("slot", "머리", "hip")
	fails += _check(Chuckchu.find_slot(rig, "머리")["bone"] == "hip", "image moved under hip")
	fails += _check(main.history.size() == hist + 3, "each move is one undo step")
	main.undo()
	fails += _check(Chuckchu.find_slot(main.rig, "머리")["bone"] != "hip", "undo puts the image back")
	rig = main.rig

	# --- real mouse drag: leg_l onto chest
	await _frames(2)
	var from: Vector2 = main.tree.get_global_transform() * _row_pos(main, "bone", "leg_l", 0.5)
	var to: Vector2 = main.tree.get_global_transform() * _row_pos(main, "bone", "chest", 0.5)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = from
	press.global_position = from
	Input.warp_mouse(from)
	root.push_input(press)
	await process_frame
	for i in 12:
		var mv := InputEventMouseMotion.new()
		var p := from.lerp(to, (i + 1) / 12.0)
		mv.position = p
		mv.global_position = p
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		mv.relative = (to - from) / 12.0
		Input.warp_mouse(p)  # Godot reads the drop spot from the real cursor
		root.push_input(mv)
		await process_frame
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("outline_drag.png"))
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = to
	rel.global_position = to
	root.push_input(rel)
	await _frames(3)
	fails += _check(Chuckchu.find_bone(main.rig, "leg_l")["parent"] == "chest", "mouse drag puts leg_l inside chest (%s)" % Chuckchu.find_bone(main.rig, "leg_l")["parent"])

	# --- delete from the menu, also in animate mode
	main.set_mode("animate")
	await _frames(2)
	cm.set_meta("target", {"type": "bone", "name": "팔_왼"})
	main._on_color_menu(main.MENU_DELETE)
	await _frames(2)
	fails += _check(Chuckchu.find_bone(main.rig, "팔_왼").is_empty(), "지우기 deletes the bone (animate mode too)")
	main.set_mode("setup")
	# a top-level bone holding images can be deleted: images go to its child
	var n0: int = main.rig["slots"].size()
	main.delete_item("bone", "root")
	fails += _check(Chuckchu.find_bone(main.rig, "root").is_empty() and main.rig["slots"].size() == n0, "top-level bone deleted, images kept")
	if args.size() > 0:
		await _frames(2)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("outline_after.png"))
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
