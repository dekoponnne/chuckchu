## Timeline keys, Unity style: click / Shift+click to select, drag on empty cells for a box,
## drag keys to move them (Ctrl = copy), Ctrl+C / Ctrl+V paste at the playhead, Delete removes.
## Space plays/stops and Z / X step frames in 움직이기 even while the outline has focus.
## <godot> --path app --script res://tests/timeline_keys_test.gd [-- <out_dir>]
extends SceneTree

const RigEdit = preload("res://editor/rig_edit.gd")

var main
var tl
var _last := Vector2.ZERO


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _pt(row: int, f: int) -> Vector2:
	var local := Vector2(tl._x_of(f), tl.HEAD_H + (row - tl.scroll) * tl.ROW_H + tl.ROW_H * 0.5)
	return tl.get_global_transform() * local


func _btn(pos: Vector2, pressed: bool, mods := {}) -> void:
	Input.warp_mouse(pos)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.shift_pressed = mods.get("shift", false)
	ev.ctrl_pressed = mods.get("ctrl", false)
	root.push_input(ev)
	_last = pos
	await process_frame


func _move(to: Vector2, mods := {}) -> void:
	var from := _last
	for i in 8:
		var p := from.lerp(to, (i + 1) / 8.0)
		Input.warp_mouse(p)
		var mv := InputEventMouseMotion.new()
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		mv.position = p
		mv.global_position = p
		mv.relative = p - _last
		mv.ctrl_pressed = mods.get("ctrl", false)
		root.push_input(mv)
		_last = p
		await process_frame


func _key(code: Key, ctrl := false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.ctrl_pressed = ctrl
	ev.pressed = true
	root.push_input(ev)
	await process_frame
	var up := ev.duplicate()
	up.pressed = false
	root.push_input(up)
	await process_frame


func _has(row: Dictionary, f: int) -> bool:
	return f in RigEdit.key_frames(main.current_anim(), row["type"], row["name"], main.fps())


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	main.set_mode("animate")
	main.set_animation("walk")
	await _frames(3)
	tl = main.timeline
	var fails := 0
	var args := OS.get_cmdline_user_args()
	var rows: Array = tl.rows()
	var visible_rows := int((tl.size.y - tl.HEAD_H) / tl.ROW_H) - 1
	# two visible rows that have a key on frame 0 (walk keys several bones there)
	var picks: Array = []
	for i in mini(rows.size(), visible_rows):
		if _has(rows[i], 0):
			picks.append(i)
	var a: int = picks[0]
	var b: int = picks[1]
	var ra: Dictionary = rows[a]
	var rb: Dictionary = rows[b]
	var n: int = main.Chuckchu.frame_count(main.rig, main.current_anim())
	var free := 1
	while _has(ra, free) or _has(rb, free) or _has(ra, free + 1) or _has(rb, free + 1):
		free += 1
	print("  rows %s / %s, free frame %d, length %d" % [ra["name"], rb["name"], free, n])

	# --- click + Shift+click
	await _btn(_pt(a, 0), true)
	await _btn(_pt(a, 0), false)
	fails += _check(tl.sel_keys.size() == 1, "click selects one key")
	await _btn(_pt(b, 0), true, {"shift": true})
	await _btn(_pt(b, 0), false, {"shift": true})
	fails += _check(tl.sel_keys.size() == 2, "Shift+click adds a second key")

	# --- drag both to the free frame
	var hist: int = main.history.size()
	await _btn(_pt(a, 0), true)
	await _move(_pt(a, free))
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("keys_drag.png"))
	await _btn(_pt(a, free), false)
	fails += _check(_has(ra, free) and _has(rb, free) and not _has(ra, 0) and not _has(rb, 0), "dragging moves both keys 0 -> %d" % free)
	fails += _check(main.history.size() == hist + 1, "one undo step")
	fails += _check(tl.is_selected(ra["type"], ra["name"], free), "selection follows the keys")
	main.undo()
	await _frames(2)
	fails += _check(_has(ra, 0) and not _has(ra, free), "undo puts them back")

	# --- box select on empty cells, then Ctrl+drag = copy
	tl.clear_selection()
	# from an empty cell right of the keys, back over frame 0
	await _btn(_pt(mini(a, b), free) + Vector2(0, -tl.ROW_H * 0.45), true)
	await _move(_pt(maxi(a, b), 0) + Vector2(-tl.frame_w * 0.45, tl.ROW_H * 0.45))
	if args.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("keys_box.png"))
	await _btn(_last, false)
	var boxed: int = tl.sel_keys.size()
	fails += _check(boxed >= 2 and tl.is_selected(ra["type"], ra["name"], 0) and tl.is_selected(rb["type"], rb["name"], 0), "box selects the keys inside (%d)" % boxed)
	await _btn(_pt(a, 0), true, {"ctrl": true})
	await _move(_pt(a, free), {"ctrl": true})
	await _btn(_pt(a, free), false, {"ctrl": true})
	fails += _check(_has(ra, 0) and _has(ra, free) and _has(rb, free), "Ctrl+drag copies (originals stay)")
	main.undo()
	await _frames(2)

	# --- Ctrl+C / Ctrl+V at the playhead
	var pf := 1
	while _has(ra, pf) or _has(rb, pf):
		pf += 1
	tl.sel_keys = [{"type": ra["type"], "name": ra["name"], "frame": 0}]
	await _key(KEY_C, true)
	main.set_frame(pf)
	await _key(KEY_V, true)
	fails += _check(_has(ra, pf) and not _has(rb, pf), "Ctrl+V pastes the copied key at the playhead (frame %d)" % pf)
	fails += _check(tl.is_selected(ra["type"], ra["name"], pf), "pasted key is selected")
	await _key(KEY_DELETE)
	fails += _check(not _has(ra, pf), "Delete removes the selected key")

	# --- several keys + Delete, while a number box still has the keyboard focus and an outline
	# item was right-clicked earlier (its menu must not take the Delete)
	main.color_menu.set_meta("target", {"type": "slot", "name": "head"})
	var slots_before: int = main.rig["slots"].size()
	var boxes: Array = main.inspector.find_children("*", "SpinBox", true, false)
	if boxes.size() > 0:
		boxes[0].get_line_edit().grab_focus()
	await _frames(1)
	var ka: Array = RigEdit.key_frames(main.current_anim(), ra["type"], ra["name"], main.fps())
	var kb: Array = RigEdit.key_frames(main.current_anim(), rb["type"], rb["name"], main.fps())
	var fa: int = ka[ka.size() - 1]
	var fb: int = kb[kb.size() - 1]
	await _btn(_pt(a, fa), true)
	await _btn(_pt(a, fa), false)
	await _btn(_pt(b, fb), true, {"shift": true})
	await _btn(_pt(b, fb), false, {"shift": true})
	fails += _check(tl.sel_keys.size() == 2, "two keys selected (%d)" % tl.sel_keys.size())
	await _key(KEY_DELETE)
	fails += _check(not _has(ra, fa) and not _has(rb, fb), "Delete removes both selected keys")
	fails += _check(main.rig["slots"].size() == slots_before, "nothing else got deleted")
	main.undo()
	await _frames(2)

	# --- box-select (no inspector rebuild) while a number box has focus, then Delete
	boxes = main.inspector.find_children("*", "SpinBox", true, false)
	if boxes.size() > 0:
		boxes[0].get_line_edit().grab_focus()
	await _frames(1)
	tl.clear_selection()
	await _btn(_pt(mini(a, b), free) + Vector2(0, -tl.ROW_H * 0.45), true)
	await _move(_pt(maxi(a, b), fa) + Vector2(-tl.frame_w * 0.45, tl.ROW_H * 0.45))
	await _btn(_last, false)
	var picked: int = tl.sel_keys.size()
	await _key(KEY_DELETE)
	fails += _check(picked > 0 and tl.sel_keys.is_empty() and not _has(ra, fa), "box select + Delete works even after typing in a number box (%d keys)" % picked)
	main.undo()
	await _frames(2)

	# --- keys that sit between frames (made at another fps) still delete
	var tr: Array = RigEdit.track(main.current_anim(), ra["type"], ra["name"], "rot")
	var off_t: float = (pf + 0.3) / main.fps()
	main.Chuckchu.set_key(tr, off_t, 10.0, "linear")
	tl.sel_keys = [{"type": ra["type"], "name": ra["name"], "frame": pf}]
	fails += _check(_has(ra, pf), "an off-grid key shows on frame %d" % pf)
	await _key(KEY_DELETE)
	fails += _check(not _has(ra, pf), "Delete removes the off-grid key too")

	# --- Space / Z / X with the outline focused
	main.tree.grab_focus()
	main.set_frame(2)
	await _key(KEY_X)
	fails += _check(main.frame() == 3, "X: next frame (%d)" % main.frame())
	await _key(KEY_Z)
	await _key(KEY_Z)
	fails += _check(main.frame() == 1, "Z: previous frame (%d)" % main.frame())
	main.set_frame(0)
	await _key(KEY_Z)
	fails += _check(main.frame() == n, "Z on frame 0 wraps to the end (%d)" % main.frame())
	await _key(KEY_SPACE)
	fails += _check(main.playing, "Space plays even with the outline focused")
	await _key(KEY_SPACE)
	fails += _check(not main.playing, "Space stops")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
