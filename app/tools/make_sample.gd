## Generates the sample character samples/hero (images + hero.chuckchu).
## Run: godot --headless --path app --script res://tools/make_sample.gd
extends SceneTree

const Chuckchu = preload("res://core/chuckchu.gd")
const RigEdit = preload("res://editor/rig_edit.gd")
const MeshTools = preload("res://editor/mesh_tools.gd")

var rig: Dictionary
var images := {}


func _init() -> void:
	var out := ProjectSettings.globalize_path("res://").path_join("../samples/hero").simplify_path()
	DirAccess.make_dir_recursive_absolute(out.path_join("images"))
	rig = Chuckchu.new_rig()
	rig["name"] = "hero"
	rig["ppu"] = 16.0
	rig["fps"] = 12.0
	_bone("root", "", 0, 0, 0, 6)
	_bone("hip", "root", 0, -20, -90, 7)
	_bone("chest", "hip", 7, 0, 0, 8)
	_bone("head", "chest", 8, 0, 0, 8)
	_bone("arm_l", "chest", 7, -5.5, 180, 10)
	_bone("arm_r", "chest", 7, 5.5, 180, 10)
	_bone("leg_l", "hip", 0, -2.5, 180, 10)
	_bone("shin_l", "leg_l", 10, 0, 0, 10)
	_bone("leg_r", "hip", 0, 2.5, 180, 10)
	_bone("shin_r", "leg_r", 10, 0, 0, 10)
	_bone("cape", "chest", 7, 0, 180, 9)
	_bone("cape2", "cape", 9, 0, 0, 9)

	var skin := Color8(240, 196, 150)
	_img("cape", 11, 18, Color8(200, 60, 60))
	_img("arm_r", 3, 11, skin.darkened(0.15))
	_img("thigh_r", 4, 11, Color8(110, 80, 60).darkened(0.15))
	_img("shin_r", 4, 11, Color8(90, 64, 48).darkened(0.15))
	_img("body", 9, 16, Color8(70, 110, 200))
	_img("thigh_l", 4, 11, Color8(110, 80, 60))
	_img("shin_l", 4, 11, Color8(90, 64, 48))
	_img("head", 11, 10, skin, true, false)
	_img("head_blink", 11, 10, skin, true, true)
	_img("arm_l", 3, 11, skin)

	_slot("cape", "cape", Vector2(0, -25.5))
	_slot("arm_r", "arm_r", Vector2(5.5, -28.5))
	_slot("thigh_r", "leg_r", Vector2(2.5, -14.5))
	_slot("shin_r", "shin_r", Vector2(2.5, -4.5))
	_slot("body", "chest", Vector2(0.5, -28))
	_slot("thigh_l", "leg_l", Vector2(-2.5, -14.5))
	_slot("shin_l", "shin_l", Vector2(-2.5, -4.5))
	_slot("head", "head", Vector2(0.5, -40))
	_swap("head", "head_blink")
	_slot("arm_l", "arm_l", Vector2(-5.5, -28.5))

	# cape -> mesh
	var s := Chuckchu.find_slot(rig, "cape")
	var sprite: Dictionary = s["attachments"]["cape"]
	var g := Chuckchu.compute_globals(rig)
	var m := MeshTools.grid_mesh(images["cape"], "cape", 3, RigEdit.sprite_global(rig, s, sprite, g))
	m["from_sprite"] = sprite.duplicate(true)
	MeshTools.auto_weights(rig, m, MeshTools.default_weight_bones(rig, "cape"), "cape")
	s["attachments"]["cape"] = m

	# idle: smooth breathing + blink
	var idle := Chuckchu.new_animation(1.0)
	_keys(idle, "hip", "pos", [[0, [0.0, -20.0]], [6, [0.0, -19.0]], [12, [0.0, -20.0]]], "ease")
	_keys(idle, "chest", "rot", [[0, 0.0], [6, 3.0], [12, 0.0]], "ease")
	_keys(idle, "head", "rot", [[0, 0.0], [6, -4.0], [12, 0.0]], "ease")
	_keys(idle, "arm_l", "rot", [[0, 180.0], [6, 174.0], [12, 180.0]], "ease")
	_keys(idle, "arm_r", "rot", [[0, 180.0], [6, 186.0], [12, 180.0]], "ease")
	_keys(idle, "cape2", "rot", [[0, 0.0], [6, 10.0], [12, 0.0]], "ease")
	RigEdit.track(idle, "slot", "head", "attachment").append_array([
		{"t": 0.0, "v": "head", "i": "step"}, {"t": 9 / 12.0, "v": "head_blink", "i": "step"}, {"t": 10 / 12.0, "v": "head", "i": "step"}])
	rig["animations"]["idle"] = idle

	# walk: pixel-style stepped
	var walk := Chuckchu.new_animation(8 / 12.0)
	walk["stepped"] = true
	_keys(walk, "leg_l", "rot", [[0, 205.0], [4, 155.0], [8, 205.0]], "linear")
	_keys(walk, "leg_r", "rot", [[0, 155.0], [4, 205.0], [8, 155.0]], "linear")
	_keys(walk, "shin_l", "rot", [[0, 0.0], [2, -35.0], [4, 0.0], [8, 0.0]], "linear")
	_keys(walk, "shin_r", "rot", [[0, 0.0], [4, 0.0], [6, -35.0], [8, 0.0]], "linear")
	_keys(walk, "arm_l", "rot", [[0, 160.0], [4, 200.0], [8, 160.0]], "linear")
	_keys(walk, "arm_r", "rot", [[0, 200.0], [4, 160.0], [8, 200.0]], "linear")
	_keys(walk, "hip", "pos", [[0, [0.0, -20.0]], [2, [0.0, -21.0]], [4, [0.0, -20.0]], [6, [0.0, -21.0]], [8, [0.0, -20.0]]], "linear")
	_keys(walk, "cape", "rot", [[0, 190.0], [8, 190.0]], "linear")
	_keys(walk, "cape2", "rot", [[0, 15.0], [4, 28.0], [8, 15.0]], "linear")
	RigEdit.track(walk, "slot", "arm_r", "order").append_array([
		{"t": 0.0, "v": 1, "i": "step"}, {"t": 4 / 12.0, "v": 9, "i": "step"}])
	rig["animations"]["walk"] = walk

	rig = Chuckchu.normalize(rig)
	for n in images:
		images[n].save_png(out.path_join("images/%s.png" % n))
		rig["images"][n] = "images/%s.png" % n
	Chuckchu.save_file(rig, out.path_join("hero.chuckchu"))
	print("sample written: ", out)
	quit(0)


func _bone(n: String, parent: String, x: float, y: float, rot: float, length: float) -> void:
	var b := Chuckchu.new_bone(n, parent)
	b["x"] = x
	b["y"] = y
	b["rot"] = rot
	b["length"] = length
	rig["bones"].append(b)


func _img(n: String, w: int, h: int, col: Color, face: bool = false, blink: bool = false) -> void:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var outline := col.darkened(0.55)
	for y in h:
		for x in w:
			var edge := x == 0 or y == 0 or x == w - 1 or y == h - 1
			img.set_pixel(x, y, outline if edge else col)
	if face:
		var eye := Color8(30, 30, 40)
		if blink:
			img.set_pixel(3, 5, eye)
			img.set_pixel(4, 5, eye)
			img.set_pixel(6, 5, eye)
			img.set_pixel(7, 5, eye)
		else:
			img.set_pixel(3, 4, eye)
			img.set_pixel(3, 5, eye)
			img.set_pixel(7, 4, eye)
			img.set_pixel(7, 5, eye)
		for x in range(0, w):
			img.set_pixel(x, 0, Color8(90, 60, 40))
			img.set_pixel(x, 1, Color8(110, 75, 50))
	images[n] = img
	rig["images"][n] = ""


func _slot(n: String, bone: String, center: Vector2) -> void:
	var s := Chuckchu.new_slot(n, bone)
	var g := Chuckchu.compute_globals(rig)
	var a := Chuckchu.new_sprite_attachment(n)
	Chuckchu.xf_to_dict(g[bone].affine_inverse() * Transform2D(0.0, center), a)
	for k in ["x", "y", "rot", "sx", "sy"]:
		a[k] = snappedf(a[k], 0.001)
	s["attachments"][n] = a
	s["attachment"] = n
	rig["slots"].append(s)


func _swap(slot: String, image: String) -> void:
	var s := Chuckchu.find_slot(rig, slot)
	var a: Dictionary = s["attachments"][s["attachment"]].duplicate(true)
	a["image"] = image
	s["attachments"][image] = a


func _keys(anim: Dictionary, bone: String, prop: String, keys: Array, interp: String) -> void:
	var tr := RigEdit.track(anim, "bone", bone, prop)
	for k in keys:
		Chuckchu.set_key(tr, k[0] / 12.0, k[1], interp)
