## Outline 미리보기: the checkbox shows a small picture beside each part (bones keep their glyph,
## padded to the same width), rows get a little taller, turning it off restores the plain list.
## <godot> --path app --script res://tests/preview_test.gd [-- <out_dir>]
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
	main.set_tree_preview(false)
	await _frames(3)
	var fails := 0
	var args := OS.get_cmdline_user_args()
	var row_h0: float = main.tree.get_item_area_rect(main._tree_item_of("slot", "head")).size.y

	fails += _check(main.preview_check.visible and main.preview_check.text == "미리보기", "미리보기 checkbox in the outline header")
	main.preview_check.button_pressed = true
	await _frames(3)
	var slot_it: TreeItem = main._tree_item_of("slot", "head")
	var bone_it: TreeItem = main._tree_item_of("bone", "hip")
	var icon: Texture2D = slot_it.get_icon(0)
	fails += _check(main.tree_preview and icon != null and icon.get_size() == Vector2(main.THUMB, main.THUMB), "part row shows a %dpx picture" % main.THUMB)
	var px := icon.get_image()
	var used := px.get_used_rect()
	fails += _check(used.size.x > 4 and used.size.y > 4, "the picture is not empty (%s)" % str(used.size))
	fails += _check(bone_it.get_icon(0).get_width() == main.THUMB, "bone glyph padded to the same width")
	var row_h1: float = main.tree.get_item_area_rect(main._tree_item_of("slot", "head")).size.y
	fails += _check(row_h1 > row_h0, "rows a little taller (%.0f -> %.0f)" % [row_h0, row_h1])
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("outline_preview.png"))

	main.set_mode("animate")
	main.set_animation("walk")
	await _frames(2)
	fails += _check(main._tree_item_of("slot", "head").get_icon(0).get_width() == main.THUMB, "still on in animate mode")
	main.set_mode("setup")
	main.preview_check.button_pressed = false
	await _frames(3)
	fails += _check(main._tree_item_of("slot", "head").get_icon(0).get_width() == 10, "off: back to the small glyph")
	main._set_left_tab("order")
	fails += _check(not main.preview_check.visible, "hidden on the 그리기 순서 tab")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
