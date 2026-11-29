## 좌우 대칭: 좌우 대칭 복사 (bone + children + images mirrored, names arm_l <-> arm_r ...),
## clash dialog (덮어쓰기 / 새 이름으로 / 취소), 반대쪽에 셋업 값 맞추기, 대칭축, one undo step,
## and that the result stays mirrored in the Godot importer scene, Unity's maths and the sprite sheet bake.
## <godot> --path app --script res://tests/mirror_test.gd [-- <out_dir>]
extends SceneTree

const Chuckchu = preload("res://core/chuckchu.gd")
const Builder = preload("res://core/chuckchu_builder.gd")
const RigEdit = preload("res://editor/rig_edit.gd")
const Baker = preload("res://editor/baker.gd")

const FLIP_Y := Transform2D(Vector2(1, 0), Vector2(0, -1), Vector2.ZERO)


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


static func _mx(ax: float) -> Transform2D:
	return Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2(2.0 * ax, 0))


static func _xf_eq(a: Transform2D, b: Transform2D, eps := 0.01) -> bool:
	return a.x.distance_to(b.x) < eps and a.y.distance_to(b.y) < eps and a.origin.distance_to(b.origin) < eps


## Every copied bone is the mirror of its source (as a normal bone: M · G · flipY) and every copied
## sprite is the exact mirror image of its source sprite (M · G_sprite).
func _is_mirror(rig: Dictionary, plan: Dictionary, ax: float) -> bool:
	var g := Chuckchu.compute_globals(rig)
	var m := _mx(ax)
	for src in plan["bones"]:
		if not _xf_eq(g[plan["bones"][src]], m * g[src] * FLIP_Y):
			print("    bone %s -> %s not mirrored" % [src, plan["bones"][src]])
			return false
	for sn in plan["slots"]:
		var s := Chuckchu.find_slot(rig, sn)
		var d := Chuckchu.find_slot(rig, plan["slots"][sn])
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			if a["type"] != "sprite":
				continue
			var want := m * RigEdit.sprite_global(rig, s, a, g)
			if not _xf_eq(RigEdit.sprite_global(rig, d, d["attachments"][an], g), want):
				print("    sprite %s/%s not mirrored" % [sn, an])
				return false
	return true


func _right_click(main, type: String, item: String) -> void:
	var it: TreeItem = main._tree_item_of(type, item)
	var r: Rect2 = main.tree.get_item_area_rect(it)
	r.position -= main.tree.get_scroll()
	var p: Vector2 = main.tree.get_global_transform() * Vector2(r.position.x + 40, r.position.y + r.size.y * 0.5)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = pressed
		ev.position = p
		ev.global_position = p
		root.push_input(ev)
		await process_frame


func _menu_has(cm: PopupMenu, id: int) -> bool:
	return cm.get_item_index(id) >= 0


func _dialog_button(d: AcceptDialog, text: String) -> Button:
	for b in d.find_children("*", "Button", true, false):
		if b.text == text:
			return b
	return null


func _shot(out_dir: String, file: String) -> void:
	if out_dir == "":
		return
	await _frames(2)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join(file))


func _initialize() -> void:
	var fails := 0
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else ""
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)

	# --- names
	var cases := {
		"arm_l": "arm_r", "arm_R": "arm_L", "l_arm": "r_arm", "hand_l_2": "hand_r_2",
		"leftArm": "rightArm", "arm_left": "arm_right", "LEFT_leg": "RIGHT_leg",
		"왼팔": "오른팔", "오른쪽다리": "왼쪽다리", "팔_좌": "팔_우", "armL": "armR",
		"leg_1": "leg_2", "arm_2": "arm_1", "leg_1_foot": "leg_2_foot",
		"head": "", "cape2": "", "label": "", "hip": "", "leg_3": "",
	}
	var bad := []
	for n in cases:
		if RigEdit.mirror_name(n) != cases[n]:
			bad.append("%s -> %s" % [n, RigEdit.mirror_name(n)])
	fails += _check(bad.is_empty(), "side names swap (_l/_r, left/right, 왼/오른, 좌/우, armL, _1/_2) %s" % [bad])

	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._open_example()
	await _frames(3)
	var cm: PopupMenu = main.color_menu

	# --- 1. cape (mesh, no side in the name) from the right-click menu -> cape_mirror, cape2_mirror
	var h0: int = main.history.size()
	await _right_click(main, "bone", "cape")
	await _frames(2)
	var mi: int = cm.get_item_index(main.MENU_MIRROR)
	fails += _check(cm.visible and mi >= 0 and cm.get_item_text(mi) == "좌우 대칭 복사", "right-click on a bone: 좌우 대칭 복사")
	await _shot(out_dir, "mirror_menu.png")
	cm.hide()
	cm.id_pressed.emit(main.MENU_MIRROR)
	await _frames(2)
	var rig: Dictionary = main.rig
	var cb := Chuckchu.find_bone(rig, "cape_mirror")
	fails += _check(not cb.is_empty() and Chuckchu.find_bone(rig, "cape2_mirror").get("parent", "") == "cape_mirror" and cb["parent"] == "chest", "cape -> cape_mirror (+ child cape2_mirror) under chest")
	fails += _check(main.sel_type == "bone" and main.sel_name == "cape_mirror", "the copy is selected")
	fails += _check(main.history.size() == h0 + 1, "one undo step")
	var plan := {"bones": {"cape": "cape_mirror", "cape2": "cape2_mirror"}, "slots": {}}
	fails += _check(_is_mirror(rig, plan, 0.0), "copied bones are mirrored about X=0")
	fails += _check(absf(cb["sx"] - 1.0) < 0.001 and absf(cb["sy"] - 1.0) < 0.001, "copied bone has normal scale (sx=%s sy=%s)" % [cb["sx"], cb["sy"]])
	var cs := Chuckchu.find_slot(rig, "cape")
	var ms := Chuckchu.find_slot(rig, "cape_mirror")
	fails += _check(not ms.is_empty() and ms["bone"] == "cape_mirror" and Chuckchu.slot_index(rig, "cape_mirror") == Chuckchu.slot_index(rig, "cape") + 1, "mesh image copied as cape_mirror, drawn right after cape")
	var a0: Dictionary = cs["attachments"]["cape"]
	var a1: Dictionary = ms["attachments"]["cape"]
	var vok: bool = a0["verts"].size() == a1["verts"].size()
	for i in range(0, a0["verts"].size(), 2):
		vok = vok and absf(float(a1["verts"][i]) + float(a0["verts"][i])) < 0.01 and absf(float(a1["verts"][i + 1]) - float(a0["verts"][i + 1])) < 0.01
	fails += _check(vok and a1["uvs"] == a0["uvs"], "mesh points mirrored, same picture coordinates")
	var wok := true
	for wl in a1["weights"]:
		for p in wl:
			wok = wok and p[0] in ["cape_mirror", "cape2_mirror", "chest"]
	fails += _check(wok, "mesh weights point at the copied bones")
	# bend the original one way and the copy the other way: skinned meshes stay mirror images
	var pb: Dictionary = Chuckchu.setup_pose(rig)["bones"]
	pb["cape"]["rot"] += 20.0
	pb["cape2"]["rot"] += 15.0
	pb["cape_mirror"]["rot"] -= 20.0
	pb["cape2_mirror"]["rot"] -= 15.0
	var rest := Chuckchu.compute_globals(rig)
	var pg := Chuckchu.compute_globals(rig, pb)
	var s0 := Chuckchu.skin_mesh(a0, "cape", rest, pg)
	var s1 := Chuckchu.skin_mesh(a1, "cape_mirror", rest, pg)
	var skok := s0.size() == s1.size()
	for i in s0.size():
		skok = skok and s1[i].distance_to(Vector2(-s0[i].x, s0[i].y)) < 0.05
	fails += _check(skok, "bent mesh copy is still the mirror image")
	main.undo()
	fails += _check(Chuckchu.find_bone(main.rig, "cape_mirror").is_empty() and Chuckchu.find_slot(main.rig, "cape_mirror").is_empty(), "undo removes the whole copy")

	# --- 2. leg_l: leg_r already exists -> dialog; 새 이름으로 -> leg_r_2, shin_r_2
	main.select("bone", "leg_l")
	main.mirror_bone("leg_l")
	await _frames(2)
	var d: AcceptDialog = main.mirror_dialog
	fails += _check(d != null and d.visible and d.dialog_text.contains("leg_r") and _dialog_button(d, "새 이름으로") != null and _dialog_button(d, "취소") != null and d.get_ok_button().text == "덮어쓰기", "existing names -> dialog 덮어쓰기 / 새 이름으로 / 취소")
	await _shot(out_dir, "mirror_dialog.png")
	_dialog_button(d, "새 이름으로").pressed.emit()
	await _frames(2)
	rig = main.rig
	plan = {"bones": {"leg_l": "leg_r_2", "shin_l": "shin_r_2"}, "slots": {"thigh_l": "thigh_r_2", "shin_l": "shin_r_2"}}
	var ok_names := true
	for k in plan["bones"]:
		ok_names = ok_names and not Chuckchu.find_bone(rig, plan["bones"][k]).is_empty()
	for k in plan["slots"]:
		ok_names = ok_names and not Chuckchu.find_slot(rig, plan["slots"][k]).is_empty()
	fails += _check(ok_names, "새 이름으로: leg_r_2, shin_r_2, images thigh_r_2, shin_r_2")
	fails += _check(_is_mirror(rig, plan, 0.0), "bones and sprites are mirror images")
	var ta: Dictionary = Chuckchu.find_slot(rig, "thigh_r_2")["attachments"]["thigh_l"]
	fails += _check(absf(ta["sx"] + 1.0) < 0.001 and absf(ta["sy"] - 1.0) < 0.001, "sprite flipped with sx = -1 (sx=%s rot=%s)" % [ta["sx"], ta["rot"]])
	fails += _check(Chuckchu.find_slot(rig, "thigh_r")["attachments"]["thigh_r"]["sx"] == 1.0, "the old leg_r images are untouched")
	main.undo()
	# 취소 changes nothing
	var hc: int = main.history.size()
	main.mirror_bone("leg_l")
	await _frames(2)
	_dialog_button(main.mirror_dialog, "취소").pressed.emit()
	await _frames(2)
	fails += _check(main.history.size() == hc and Chuckchu.find_bone(main.rig, "leg_r_2").is_empty(), "취소 changes nothing")

	# --- 3. 덮어쓰기: leg_r (moved off on purpose) becomes the mirror of leg_l; its keys stay
	rig = main.rig
	var walk_has: bool = rig["animations"]["walk"]["bones"].has("leg_r")
	var lr := Chuckchu.find_bone(rig, "leg_r")
	lr["rot"] = float(lr["rot"]) + 25.0
	lr["x"] = float(lr["x"]) + 3.0
	main.commit()
	var nb: int = rig["bones"].size()
	var ns: int = rig["slots"].size()
	var h3: int = main.history.size()
	main.mirror_bone("leg_l")
	await _frames(2)
	main.mirror_dialog.get_ok_button().pressed.emit()
	await _frames(2)
	rig = main.rig
	plan = {"bones": {"leg_l": "leg_r", "shin_l": "shin_r"}, "slots": {"thigh_l": "thigh_r", "shin_l": "shin_r"}}
	fails += _check(rig["bones"].size() == nb and rig["slots"].size() == ns, "덮어쓰기 adds nothing new")
	fails += _check(_is_mirror(rig, plan, 0.0), "덮어쓰기: leg_r, shin_r and their images are now the mirror")
	fails += _check(rig["animations"]["walk"]["bones"].has("leg_r") == walk_has, "leg_r keeps its animation keys")
	fails += _check(main.history.size() == h3 + 1, "덮어쓰기 is one undo step")
	main.undo()
	main.undo()

	# --- 4. 반대쪽에 셋업 값 맞추기 from the menu: arm_r goes to the mirrored spot, images untouched
	rig = main.rig
	var ar := Chuckchu.find_bone(rig, "arm_r")
	ar["rot"] = 150.0
	ar["y"] = 8.0
	main.commit()
	main.rebuild()
	await _frames(2)
	await _right_click(main, "bone", "arm_l")
	await _frames(2)
	fails += _check(_menu_has(cm, main.MENU_MATCH) and cm.get_item_text(cm.get_item_index(main.MENU_MATCH)).contains("arm_r"), "menu: 반대쪽에 셋업 값 맞추기 → arm_r")
	cm.hide()
	var att_before: Dictionary = Chuckchu.find_slot(rig, "arm_r")["attachments"]["arm_r"].duplicate()
	cm.id_pressed.emit(main.MENU_MATCH)
	await _frames(2)
	rig = main.rig
	var g := Chuckchu.compute_globals(rig)
	fails += _check(_xf_eq(g["arm_r"], _mx(0) * g["arm_l"] * FLIP_Y), "arm_r matches the mirror of arm_l")
	fails += _check(Chuckchu.find_slot(rig, "arm_r")["attachments"]["arm_r"] == att_before, "arm_r image left alone")
	fails += _check(absf(float(Chuckchu.find_bone(rig, "arm_r")["rot"]) - 180.0) < 0.01, "arm_r rot back to 180 (%s)" % Chuckchu.find_bone(rig, "arm_r")["rot"])
	main.undo()
	main.undo()

	# --- 5. 대칭축: 부모 본 위치 (character moved off X=0; arm_l raised so the copy is easy to see)
	rig = main.rig
	Chuckchu.find_bone(rig, "root")["x"] = 12.0
	Chuckchu.find_bone(rig, "arm_l")["rot"] = 120.0
	main.commit()
	main.select("bone", "arm_l")
	main.set_mirror_axis("parent")
	await _frames(2)
	var axis_opt: OptionButton = null
	for o in main.inspector.find_children("*", "OptionButton", true, false):
		if o.get_item_count() == 2 and o.get_item_text(o.selected).begins_with("부모 본"):
			axis_opt = o
	fails += _check(axis_opt != null, "inspector: 대칭축 shows 부모 본 위치")
	var chest_x: float = Chuckchu.compute_globals(rig)["chest"].origin.x
	main.mirror_now("arm_l", false)  # arm_r exists -> new name
	await _frames(2)
	rig = main.rig
	fails += _check(absf(chest_x - 12.0) < 0.01 and _is_mirror(rig, {"bones": {"arm_l": "arm_r_2"}, "slots": {"arm_l": "arm_r_2"}}, chest_x), "부모 본 기준: mirrored about the chest line x=%s" % chest_x)
	await _shot(out_dir, "mirror_parent_axis.png")
	main.set_mirror_axis("center")

	# --- 6. inspector button, Godot importer scene, Unity maths
	main.select("bone", "head")
	await _frames(2)
	var btn: Button = null
	for b in main.inspector.find_children("*", "Button", true, false):
		if b.text == "좌우 대칭 복사":
			btn = b
	fails += _check(btn != null, "inspector: 좌우 대칭 복사 button")
	if btn != null:
		btn.pressed.emit()
		await _frames(2)
	rig = main.rig
	fails += _check(not Chuckchu.find_bone(rig, "head_mirror").is_empty() and _is_mirror(rig, {"bones": {"head": "head_mirror"}, "slots": {"head": "head_mirror"}}, 0.0), "button makes head_mirror (mirrored about X=0)")
	await _shot(out_dir, "mirror_after.png")

	# importer: build the scene like chuckchu_import.gd (pack + instantiate), compare sprite nodes
	var bld = Builder.new()
	var sc_root: Node2D = bld.build(rig, func(_n): return null)
	_own(sc_root, sc_root)
	var packed := PackedScene.new()
	packed.pack(sc_root)
	sc_root.free()
	var inst: Node2D = packed.instantiate()
	root.add_child(inst)
	await _frames(1)
	g = Chuckchu.compute_globals(rig)
	var imp_ok := true
	for sn in ["arm_r_2", "head_mirror", "arm_l"]:
		var s := Chuckchu.find_slot(rig, sn)
		for an in s["attachments"]:
			var node: Node2D = inst.find_child(Builder.safe_name(sn + "__" + an), true, false)
			var want := RigEdit.sprite_global(rig, s, s["attachments"][an], g)
			if node == null or not _xf_eq(inst.global_transform.affine_inverse() * node.global_transform, want):
				imp_ok = false
				print("    importer node %s/%s differs" % [sn, an])
	fails += _check(imp_ok, "Godot importer scene: flipped sprites land where the app draws them")
	inst.queue_free()
	# Unity: T(x,-y)·R(-rot)·S(sx,sy) per node, parent · child; must equal flipY · global · flipY
	var u_ok := true
	for sn in ["arm_r_2", "head_mirror"]:
		var s := Chuckchu.find_slot(rig, sn)
		var a: Dictionary = s["attachments"][s["attachment"]]
		var chain: Array = [a]
		var bn: String = s["bone"]
		while bn != "":
			var b := Chuckchu.find_bone(rig, bn)
			chain.push_front(b)
			bn = b["parent"]
		var u := Transform2D.IDENTITY
		for p in chain:
			u = u * Transform2D(deg_to_rad(-float(p["rot"])), Vector2(float(p["sx"]), float(p["sy"])), 0.0, Vector2(float(p["x"]), -float(p["y"])))
		u_ok = u_ok and _xf_eq(u, FLIP_Y * RigEdit.sprite_global(rig, s, a, g) * FLIP_Y)
	fails += _check(u_ok, "Unity importer maths (y→-y, rot→-rot, localScale sx<0) gives the same mirrored sprite")
	main.dirty = false

	# --- 7. sprite sheet bake of a small one-sided rig: the copy bakes as an exact mirror image
	var img := Image.create(6, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.4, 1.0))
	img.set_pixel(0, 0, Color(1, 0, 0))
	img.set_pixel(1, 3, Color(0, 1, 0))
	var tr := Chuckchu.new_rig()
	tr["name"] = "mirror_bake"
	tr["images"]["arrow"] = "images/arrow.png"
	var b0 := Chuckchu.new_bone("root")
	var b1 := Chuckchu.new_bone("arm_l", "root")
	b1["x"] = -8.0
	b1["y"] = -2.0
	b1["rot"] = 90.0
	tr["bones"] = [b0, b1]
	var sl := Chuckchu.new_slot("arm_l", "arm_l")
	var sa := Chuckchu.new_sprite_attachment("arrow")
	sa["x"] = 4.0
	sa["rot"] = -90.0
	sl["attachments"]["arrow"] = sa
	sl["attachment"] = "arrow"
	tr["slots"] = [sl]
	tr["animations"]["idle"] = Chuckchu.new_animation(1.0 / 12.0)
	RigEdit.mirror_copy(tr, "arm_l")
	var tex := ImageTexture.create_from_image(img)
	var bake_dir: String = out_dir if out_dir != "" else OS.get_user_data_dir().path_join("mirror_test_bake")
	var msg: String = await Baker.bake(root, tr, func(_n): return tex, {"arrow": img}, bake_dir)
	var sheet := Image.load_from_file(bake_dir.path_join("mirror_bake_sheet.png"))
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(bake_dir.path_join("mirror_bake_sheet.json")))
	var ox := int(meta["origin"][0])
	var cw := int(meta["cell"][0])
	var sym := sheet != null
	var opaque := 0
	if sym:
		for y in sheet.get_height():
			for x in cw:
				var c := sheet.get_pixel(x, y)
				if c.a < 0.5:
					continue
				opaque += 1
				var mxp := 2 * ox - 1 - x  # pixel x covers [x - ox, x - ox + 1) -> mirror covers [-(x-ox)-1, -(x-ox))
				if mxp < 0 or mxp >= cw or not sheet.get_pixel(mxp, y).is_equal_approx(c):
					sym = false
	fails += _check(sym and opaque == 2 * 24, "sprite sheet: the copy is the exact mirror image (%d px) %s" % [opaque, msg.get_slice("\n", 0)])

	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)


func _own(node: Node, owner: Node) -> void:
	for c in node.get_children():
		c.owner = owner
		_own(c, owner)
