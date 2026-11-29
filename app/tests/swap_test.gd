## Swap images: in the Aseprite layer picker, dragging a layer onto another groups it as that part's
## swap image (untick to split it back); 클립보드에서 붙여넣기 adds the copied picture as <part>_2.
## Uses the real clipboard (it is overwritten). Needs an Aseprite file with at least 3 layers.
## <godot> --path app --script res://tests/swap_test.gd -- <file.aseprite> [<out_dir>]
extends SceneTree

const Ase = preload("res://editor/aseprite.gd")


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Root-viewport position of a control inside the (embedded) picker window.
func _at(picker: Window, c: Control) -> Vector2:
	return Vector2(picker.position) + c.get_global_rect().get_center()


var _last := Vector2.ZERO


func _mouse(pos: Vector2, pressed, motion: bool) -> void:
	Input.warp_mouse(pos)  # Godot reads the drop spot from the real cursor
	var ev: InputEventMouse
	if motion:
		var mv := InputEventMouseMotion.new()
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		mv.relative = pos - _last
		ev = mv
	else:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		ev = mb
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev)
	_last = pos
	await process_frame


func _set_clipboard_png(path: String) -> void:
	var ps := "Add-Type -AssemblyName System.Windows.Forms; $ms = New-Object IO.MemoryStream(,[IO.File]::ReadAllBytes('%s')); $do = New-Object Windows.Forms.DataObject; $do.SetData('PNG', $ms); [Windows.Forms.Clipboard]::SetDataObject($do, $true)" % ProjectSettings.globalize_path(path)
	OS.execute("powershell", ["-NoProfile", "-STA", "-Command", ps])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var ase: String = args[0]
	var out: String = args[1] if args.size() > 1 else ""
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var fails := 0

	# --- picker: drag one layer onto another
	main.import_images([ase], "")
	await _frames(4)
	var pk = main.active_picker
	var parts: Array = []
	for r in pk.rows:
		if not r["check"].disabled and pk._is_part_layer(r["layer"]):
			parts.append(r)
	var src: Dictionary = parts[0]
	var dst: Dictionary = parts[1]
	var src_i: int = src["layer"]["index"]
	var dst_i: int = dst["layer"]["index"]
	var src_name: String = src["layer"]["name"]
	var dst_name: String = dst["layer"]["name"]
	var n_parts: int = parts.size()
	var from := _at(pk, src["check"])
	var to := _at(pk, dst["check"])
	await _mouse(from, true, false)
	for i in 10:
		await _mouse(from.lerp(to, (i + 1) / 10.0), null, true)
	if out != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join("swap_dragging.png"))
	await _mouse(to, false, false)
	await _frames(3)
	fails += _check(pk.swap_of.get(src_i, -1) == dst_i, "drag %s onto %s groups it as a swap" % [src_name, dst_name])
	var swap_row: Dictionary = {}
	for r in pk.rows:
		if r["swap"]:
			swap_row = r
	fails += _check(not swap_row.is_empty() and swap_row["layer"]["index"] == src_i and swap_row["check"].button_pressed, "swap row shown under the part, ticked")
	fails += _check(pk._count_label.text.contains("교체용 1개"), "count shows the swap (%s)" % pk._count_label.text)
	if out != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join("swap_grouped.png"))

	# drag the swap row: a slot slides open above the list; dropping there splits it back out
	var out_from := _at(pk, swap_row["check"])
	await _mouse(out_from, true, false)
	for i in 4:
		await _mouse(out_from + Vector2(0, -3 * (i + 1)), null, true)
	await create_timer(0.3).timeout
	fails += _check(pk.out_zone.visible and pk.out_zone.size.y >= 39.0, "dragging a swap opens the slot above the list (%.0f px)" % pk.out_zone.size.y)
	var zone_at := _at(pk, pk.out_zone)
	for i in 8:
		await _mouse(out_from.lerp(zone_at, (i + 1) / 8.0), null, true)
	if out != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join("swap_zone.png"))
	await _mouse(zone_at, false, false)
	await _frames(3)
	fails += _check(not pk.swap_of.has(src_i), "dropping on the slot splits it back out")
	await create_timer(0.3).timeout
	fails += _check(not pk.out_zone.visible, "the slot closes after the drop")
	pk.group_as_swap(src_i, dst_i)
	await _frames(3)
	for r in pk.rows:
		if r["swap"]:
			swap_row = r

	# untick -> back to its own part
	swap_row["check"].button_pressed = false
	await _frames(3)
	fails += _check(not pk.swap_of.has(src_i), "unticking splits it back out")
	var back := false
	for r in pk.rows:
		if r["layer"]["index"] == src_i and not r["swap"] and r["check"].button_pressed:
			back = true
	fails += _check(back, "it is a ticked part again")

	# group again and import
	pk.group_as_swap(src_i, dst_i)
	await _frames(3)
	pk._on_confirmed()
	await _frames(4)
	var rig: Dictionary = main.rig
	var slot: Dictionary = main.Chuckchu.find_slot(rig, dst_name)
	fails += _check(main.Chuckchu.find_slot(rig, src_name).is_empty(), "%s is not its own part" % src_name)
	fails += _check(not slot.is_empty() and slot["attachments"].size() == 2 and slot["attachment"] == dst_name, "%s has 2 images, shows its own" % dst_name)
	fails += _check(rig["slots"].size() == n_parts - 1, "%d parts made (%d)" % [n_parts - 1, rig["slots"].size()])
	var src_att: Dictionary = slot["attachments"].get(src_name, {})
	fails += _check(rig["sources"].has(src_att.get("image", "")), "the swap image keeps its Aseprite link (live reload)")

	# --- paste from the clipboard: whole canvas lands at the layer's spot
	var other: Dictionary = rig["slots"][rig["slots"].size() - 1]
	if other["name"] == dst_name:
		other = rig["slots"][0]
	var doc: Dictionary = Ase.read(ase)
	var canvas_png := OS.get_user_data_dir().path_join("swap_canvas.png")
	var oth_layer := -1
	for l in doc["layers"]:
		if l["name"] == other["name"]:
			oth_layer = l["index"]
	Ase.layer_image(doc, oth_layer, 0).save_png(canvas_png)
	_set_clipboard_png(canvas_png)
	main.select("slot", dst_name)
	await _frames(2)
	var hist: int = main.history.size()
	var key := InputEventKey.new()
	key.keycode = KEY_V
	key.ctrl_pressed = true
	key.pressed = true
	root.push_input(key)
	await _frames(3)
	slot = main.Chuckchu.find_slot(main.rig, dst_name)
	var pasted := dst_name + "_2"
	fails += _check(slot["attachments"].has(pasted) and slot["attachments"].size() == 3, "Ctrl+V adds '%s' (once) %s" % [pasted, str(slot["attachments"].keys())])
	fails += _check(main.history.size() == hist + 1, "one undo step")
	if slot["attachments"].has(pasted):
		var g: Dictionary = main.Chuckchu.compute_globals(main.rig)
		var oa: Dictionary = other["attachments"][other["attachment"]]
		var pa: Dictionary = slot["attachments"][pasted]
		var ow: Vector2 = (g[other["bone"]] * main.Chuckchu.local_xf(oa)).origin
		var pw: Vector2 = (g[slot["bone"]] * main.Chuckchu.local_xf(pa)).origin
		fails += _check(ow.distance_to(pw) < 0.01, "whole-canvas copy lands where %s is (%s vs %s)" % [other["name"], str(ow), str(pw)])

	# a small copied selection is centred on the part's current image
	var small := Image.create(6, 4, false, Image.FORMAT_RGBA8)
	small.fill(Color(1, 0, 0, 1))
	var small_png := OS.get_user_data_dir().path_join("swap_small.png")
	small.save_png(small_png)
	_set_clipboard_png(small_png)
	main.inspector.rebuild()
	await _frames(2)
	var btn: Button = null
	for b in main.inspector.find_children("*", "Button", true, false):
		if b.text == "교체용 이미지 클립보드에서 붙여넣기":
			btn = b
	fails += _check(btn != null, "inspector has the clipboard button")
	if btn != null:
		btn.pressed.emit()
		await _frames(3)
	slot = main.Chuckchu.find_slot(main.rig, dst_name)
	var p3 := dst_name + "_3"
	fails += _check(slot["attachments"].has(p3) and main.images[p3].get_size() == Vector2i(6, 4), "button adds '%s' (6x4)" % p3)
	if slot["attachments"].has(p3):
		var cur: Dictionary = slot["attachments"][slot["attachment"]]
		fails += _check(Vector2(cur["x"], cur["y"]).distance_to(Vector2(slot["attachments"][p3]["x"], slot["attachments"][p3]["y"])) < 0.01, "centred on the shown image")
	if out != "":
		await _frames(2)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join("swap_pasted.png"))
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
