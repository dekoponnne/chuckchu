## Draw order keys (Spine's Draw Order timeline): reordering in 움직이기 keys the whole order on the
## current frame (held until the next one), a 그리기 순서 row in the timeline whose keys move /
## delete together, and the order survives save. Writes a Godot test project for an import check.
## <godot> --path app --script res://tests/draworder_test.gd [-- <out_dir>]
extends SceneTree

const Chuckchu = preload("res://core/chuckchu.gd")


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _order_at(main, f: int) -> Array:
	main.set_frame(f)
	return main.draw_order_now()


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	main.set_mode("animate")
	main.set_animation("walk")
	await _frames(2)
	var fails := 0
	var setup: Array = _order_at(main, 0)
	var back_i := setup.size() - 1
	var base: Array = []  # the example's own order per frame (walk already moves arm_r at frame 4)
	for fr in 9:
		base.append(_order_at(main, fr))

	# reorder at frame 3: head goes to the back
	main.set_frame(3)
	main.move_slot_to("head", back_i)
	var o3: Array = _order_at(main, 3)
	fails += _check(o3[back_i] == "head", "frame 3: head drawn at the back")
	fails += _check(_order_at(main, 2) == base[2], "frame 2: order unchanged")
	fails += _check(_order_at(main, 6)[back_i] == "head", "held until the next order key (frame 6)")
	main.set_frame(3)
	var zs := {}
	for s in main.rig["slots"]:
		zs[s["name"]] = main.pose["slots"][s["name"]]["order"]
	var lowest := true
	for n in zs:
		if n != "head" and zs[n] <= zs["head"]:
			lowest = false
	fails += _check(lowest, "head has the lowest z on frame 3")
	var nkeys := 0
	for sn in main.current_anim()["slots"]:
		for k in main.current_anim()["slots"][sn].get("order", []):
			if roundi(float(k["t"]) * main.fps()) == 3:
				nkeys += 1
	fails += _check(nkeys == main.rig["slots"].size(), "frame 3 holds an order key for every slot (the whole order)")

	# timeline row
	var tl = main.timeline
	var rows: Array = tl.rows()
	fails += _check(rows[0]["type"] == "draworder" and 3 in tl.row_frames(main.current_anim(), rows[0]), "그리기 순서 row on top with a key at 3")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		main._set_left_tab("order")
		tl.sel_keys = [{"type": "draworder", "name": "", "frame": 3, "prop": ""}]
		await _frames(3)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("draworder.png"))

	# move the order key 3 -> 5
	var sel: Array = main.timeline_move_selection([{"type": "draworder", "name": "", "frame": 3, "prop": ""}], 2, false)
	fails += _check(_order_at(main, 3) == base[3] and _order_at(main, 5)[back_i] == "head", "moving the 그리기 순서 key moves the whole order (3 -> 5)")
	fails += _check(sel[0]["type"] == "draworder" and sel[0]["frame"] == 5, "selection follows")

	# 앞으로 button in 움직이기 keys too
	main.set_frame(5)
	main.select("slot", "head")
	main._move_selected_slot(1)
	fails += _check(_order_at(main, 5)[back_i - 1] == "head", "앞으로 moves it one step forward on this frame")

	# save / open
	var path := OS.get_user_data_dir().path_join("draworder_test/hero.chuckchu")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	main._write_project(path, false)
	var gdir := OS.get_user_data_dir().path_join("draworder_test/godot")
	DirAccess.make_dir_recursive_absolute(gdir)
	var f := FileAccess.open(gdir.path_join("project.godot"), FileAccess.WRITE)
	f.store_string('config_version=5\n\n[application]\n\nconfig/name="DrawOrder"\n')
	f.close()
	fails += _check(main.export_to_engine("godot", gdir) == "", "exported to a Godot test project")
	main.open_path(path)
	main.set_mode("animate")
	main.set_animation("walk")
	fails += _check(_order_at(main, 5)[back_i - 1] == "head", "order keys survive save and open")

	# delete the order key
	main.delete_keys_sel([{"type": "draworder", "name": "", "frame": 5, "prop": ""}])
	fails += _check(_order_at(main, 5) == base[5], "deleting the 그리기 순서 key gives back the earlier order")
	main.undo()
	fails += _check(_order_at(main, 5)[back_i - 1] == "head", "undo brings it back")

	# setup mode still edits the setup order
	main.set_mode("setup")
	await _frames(1)
	var before_setup: Array = main.draw_order_now()
	main.move_slot_to("body", 0)
	fails += _check(main.draw_order_now()[0] == "body" and main.rig["slots"][main.rig["slots"].size() - 1]["name"] == "body", "setup mode: reorder changes the setup order")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
