## 픽셀 스냅 chip: on = moving a bone lands on whole pixels (parts on half pixels), off = free
## movement; Shift flips it for one drag.
## <godot> --path app --script res://tests/snap_test.gd [-- <out_dir>]
extends SceneTree


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _frac(v: float) -> float:
	return absf(v - roundf(v))


## Drags the selected item with the move tool by `by` world pixels.
func _drag(main, by: Vector2, shift: bool) -> void:
	var ov = main.overlay
	var start: Vector2 = ov.drag.get("start", Vector2.ZERO)
	var wp := Vector2(0.3, 0.2)
	if main.sel_type == "bone":
		wp = main.Chuckchu.compute_globals(main.rig)[main.sel_name].origin
	else:
		var s: Dictionary = main.selected_slot()
		var a: Dictionary = s["attachments"][s["attachment"]]
		wp = main.Chuckchu.compute_globals(main.rig)[s["bone"]] * Vector2(a["x"], a["y"])
	ov._press(wp, shift)
	ov._drag_move(wp + by * 0.5, shift)
	ov._drag_move(wp + by, shift)
	ov._release(wp + by)
	await process_frame


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	main.set_tool(main.Tool.MOVE)
	await _frames(2)
	var fails := 0
	fails += _check(main.snap_chip != null and main.snap_chip.button_pressed and main.pixel_snap, "픽셀 스냅 chip, on by default")
	var odd := Vector2(3.37, -2.21)

	main.select("bone", "arm_l")
	await _drag(main, odd, false)
	var b: Dictionary = main.Chuckchu.find_bone(main.rig, "arm_l")
	fails += _check(_frac(b["x"]) < 0.001 and _frac(b["y"]) < 0.001, "snap on: bone lands on whole pixels (%.2f, %.2f)" % [b["x"], b["y"]])

	main.snap_chip.button_pressed = false
	await _frames(1)
	fails += _check(not main.pixel_snap, "chip turns it off")
	await _drag(main, odd, false)
	b = main.Chuckchu.find_bone(main.rig, "arm_l")
	fails += _check(_frac(b["x"]) > 0.05 or _frac(b["y"]) > 0.05, "snap off: bone moves freely (%.2f, %.2f)" % [b["x"], b["y"]])
	await _drag(main, odd, true)
	b = main.Chuckchu.find_bone(main.rig, "arm_l")
	fails += _check(_frac(b["x"]) < 0.001 and _frac(b["y"]) < 0.001, "snap off + Shift: snaps for that drag (%.2f, %.2f)" % [b["x"], b["y"]])

	main.show_bones = false  # so the click lands on the picture, not the head bone
	main.select("slot", "head")
	await _frames(1)
	await _drag(main, odd, false)
	var s: Dictionary = main.selected_slot()
	var a: Dictionary = s["attachments"][s["attachment"]]
	fails += _check(_frac(a["x"] * 2.0) > 0.05 or _frac(a["y"] * 2.0) > 0.05, "snap off: part moves freely (%.2f, %.2f)" % [a["x"], a["y"]])
	main.snap_chip.button_pressed = true
	await _frames(1)
	await _drag(main, odd, false)
	a = main.selected_slot()["attachments"][s["attachment"]]
	fails += _check(_frac(a["x"] * 2.0) < 0.001 and _frac(a["y"] * 2.0) < 0.001, "snap on: part lands on half pixels (%.2f, %.2f)" % [a["x"], a["y"]])
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
