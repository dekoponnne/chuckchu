## Scale X / Y: split keys (scale_x / scale_y tracks), property rows in the timeline, merging back,
## save / open, and the canvas scale tool with Ctrl (one axis). Writes a Godot test project with a
## split animation to user://scale_split_test for an import check.
## <godot> --path app --script res://tests/scale_split_test.gd [-- <out_dir>]
extends SceneTree

const Chuckchu = preload("res://core/chuckchu.gd")
const RigEdit = preload("res://editor/rig_edit.gd")


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _frames_of(main, prop: String) -> Array:
	var out: Array = []
	for k in RigEdit.item_tracks(main.current_anim(), "bone", "hip").get(prop, []):
		out.append(int(round(float(k["t"]) * main.fps())))
	return out


func _ctrl(on: bool) -> void:
	var k := InputEventKey.new()
	k.keycode = KEY_CTRL
	k.pressed = on
	Input.parse_input_event(k)
	Input.flush_buffered_events()


func _initialize() -> void:
	var fails := 0
	# --- core
	var tr := {"scale": [{"t": 0.0, "v": [1.0, 1.0], "i": "linear"}], "scale_x": [{"t": 0.0, "v": 2.0, "i": "linear"}]}
	var rig0 := Chuckchu.normalize({"bones": [{"name": "a"}], "animations": {"x": {"length": 1.0, "bones": {"a": tr}}}})
	var nt: Dictionary = rig0["animations"]["x"]["bones"]["a"]
	fails += _check(nt.has("scale_x") and nt["scale_x"][0]["v"] is float, "file loading keeps scale_x as a number")
	var pose := Chuckchu.sample_pose(rig0, rig0["animations"]["x"], 0.0)
	fails += _check(is_equal_approx(pose["bones"]["a"]["sx"], 2.0) and is_equal_approx(pose["bones"]["a"]["sy"], 1.0), "scale_x wins over scale's X")

	# --- editor
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	main.set_mode("animate")
	main.set_animation("walk")
	main.select("bone", "hip")
	main.set_frame(0)
	main.set_bone_values("hip", {"sx": 1.2})
	main.set_frame(4)
	main.set_bone_values("hip", {"sy": 0.8})
	main.commit()
	var before: Array = []
	for f in 9:
		var p: Dictionary = Chuckchu.sample_pose(main.rig, main.current_anim(), f / main.fps())["bones"]["hip"]
		before.append([p["sx"], p["sy"]])
	main.set_scale_split("hip", true)
	await _frames(2)
	var t2 := RigEdit.item_tracks(main.current_anim(), "bone", "hip")
	fails += _check(t2.has("scale_x") and t2.has("scale_y") and not t2.has("scale"), "split: scale -> scale_x + scale_y")
	var same := true
	for f in 9:
		var p: Dictionary = Chuckchu.sample_pose(main.rig, main.current_anim(), f / main.fps())["bones"]["hip"]
		same = same and is_equal_approx(p["sx"], before[f][0]) and is_equal_approx(p["sy"], before[f][1])
	fails += _check(same, "split keeps the motion the same")
	var props: Array = main.timeline.rows().filter(func(r): return r["name"] == "hip" and r["prop"] != "").map(func(r): return r["prop"])
	fails += _check("scale_x" in props and "scale_y" in props, "timeline opens hip into property rows %s" % str(props))
	var cb: CheckBox = null
	for c in main.inspector.find_children("*", "CheckBox", true, false):
		if c.text == "크기 X·Y 키 따로":
			cb = c
	fails += _check(cb != null and cb.button_pressed, "inspector checkbox shows it is split")

	# X key alone
	main.set_frame(2)
	main.set_bone_values("hip", {"sx": 1.5})
	fails += _check(2 in _frames_of(main, "scale_x") and not 2 in _frames_of(main, "scale_y"), "changing 크기 X keys only scale_x")
	# move only the X key (property row selection)
	var sel: Array = main.timeline_move_selection([{"type": "bone", "name": "hip", "frame": 2, "prop": "scale_x"}], 1, false)
	fails += _check(3 in _frames_of(main, "scale_x") and not 2 in _frames_of(main, "scale_x") and sel[0].get("prop") == "scale_x", "moving a scale_x key leaves scale_y alone")
	# curve on Y only
	main.keys_set_interp([{"type": "bone", "name": "hip", "frame": 0, "prop": "scale_y"}], "curve", main.CURVE_PRESETS["ease_out"])
	var ky: Dictionary = RigEdit.item_tracks(main.current_anim(), "bone", "hip")["scale_y"][0]
	var kx: Dictionary = RigEdit.item_tracks(main.current_anim(), "bone", "hip")["scale_x"][0]
	fails += _check(ky["i"] == "curve" and kx["i"] != "curve", "curve on scale_y only")
	# real clicks on a property row
	await _frames(2)
	var rows: Array = main.timeline.rows()
	var ri := -1
	for i in rows.size():
		if rows[i]["name"] == "hip" and rows[i]["prop"] == "scale_x":
			ri = i
	var tl = main.timeline
	var pt: Vector2 = tl.get_global_transform() * Vector2(tl._x_of(3), tl.HEAD_H + (ri - tl.scroll) * tl.ROW_H + tl.ROW_H * 0.5)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pt
		ev.global_position = pt
		Input.warp_mouse(pt)
		root.push_input(ev)
		await process_frame
	fails += _check(tl.sel_keys.size() == 1 and tl.sel_keys[0].get("prop") == "scale_x" and tl.sel_keys[0]["frame"] == 3, "clicking the 크기 X row picks just that key")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		main.inspector.rebuild()
		await _frames(2)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("scale_split.png"))

	# save / open keeps it split, then a Godot project for the import check
	var gdir := OS.get_user_data_dir().path_join("scale_split_test/godot")
	DirAccess.make_dir_recursive_absolute(gdir)
	var f := FileAccess.open(gdir.path_join("project.godot"), FileAccess.WRITE)
	f.store_string('config_version=5\n\n[application]\n\nconfig/name="ScaleSplit"\n')
	f.close()
	fails += _check(main.export_to_engine("godot", gdir) == "", "exported to a Godot test project")
	var path := OS.get_user_data_dir().path_join("scale_split_test/hero.chuckchu")
	main._write_project(path, false)
	var expect: Array = []
	for fr in 9:
		var p: Dictionary = Chuckchu.sample_pose(main.rig, main.current_anim(), fr / main.fps())["bones"]["hip"]
		expect.append([p["sx"], p["sy"]])
	main.open_path(path)
	main.set_mode("animate")
	main.set_animation("walk")
	fails += _check(RigEdit.is_scale_split(main.current_anim(), "hip"), "split survives save and open")

	# merge back
	main.set_scale_split("hip", false)
	var t3 := RigEdit.item_tracks(main.current_anim(), "bone", "hip")
	same = t3.has("scale") and not t3.has("scale_x")
	for fr in [0, 3, 4]:  # frames a key sits on (between keys the merged track may differ)
		var p: Dictionary = Chuckchu.sample_pose(main.rig, main.current_anim(), fr / main.fps())["bones"]["hip"]
		same = same and absf(p["sx"] - expect[fr][0]) < 0.001 and absf(p["sy"] - expect[fr][1]) < 0.001
	fails += _check(same, "merging back keeps the values on every keyed frame")
	main.undo()
	fails += _check(RigEdit.is_scale_split(main.current_anim(), "hip"), "undo splits it again")

	# --- canvas scale tool, Ctrl = one axis (setup mode)
	main.set_mode("setup")
	main.set_tool(main.Tool.SCALE)
	main.select("bone", "arm_l")
	await _frames(2)
	var ov = main.overlay
	var g: Transform2D = main.pose_g["arm_l"]
	var b: Dictionary = Chuckchu.find_bone(main.rig, "arm_l")
	var sx0: float = b["sx"]
	var sy0: float = b["sy"]
	var along := Vector2.from_angle(g.get_rotation())
	var start := g.origin + along * 10.0
	_ctrl(true)
	ov._press(start, false)
	ov._drag_move(start + along * 2.0, false)
	ov._drag_move(start + along * 5.0, false)
	ov._release(start + along * 5.0)
	b = Chuckchu.find_bone(main.rig, "arm_l")
	fails += _check(b["sx"] > sx0 * 1.3 and is_equal_approx(b["sy"], sy0), "Ctrl+drag along the bone: X only (%.2f, %.2f)" % [b["sx"], b["sy"]])
	var across := Vector2.from_angle(g.get_rotation() + PI * 0.5)
	start = g.origin + across * 10.0
	sx0 = b["sx"]
	ov._press(start, false)
	ov._drag_move(start + across * 2.0, false)
	ov._drag_move(start - across * 3.0, false)
	ov._release(start - across * 3.0)
	b = Chuckchu.find_bone(main.rig, "arm_l")
	fails += _check(b["sy"] < sy0 and is_equal_approx(b["sx"], sx0), "Ctrl+drag across the bone: Y only (%.2f, %.2f)" % [b["sx"], b["sy"]])
	_ctrl(false)
	start = g.origin + along * 10.0
	sx0 = b["sx"]
	sy0 = b["sy"]
	ov._press(start, false)
	ov._drag_move(start + along * 5.0, false)
	ov._release(start + along * 5.0)
	b = Chuckchu.find_bone(main.rig, "arm_l")
	fails += _check(b["sx"] > sx0 and absf(b["sx"] / sx0 - b["sy"] / sy0) < 0.02, "without Ctrl: both axes together")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
