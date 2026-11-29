## Normal maps / light masks per image and the lit preview. Child node of main.
## rig["lighting"] (editor settings) = {enabled, light: {...}, parts: {image: generator settings}}
## rig["normals"] / rig["masks"] (export) = {image: "images/<image>_n.png"} written on save.
extends Node

const Ui = preload("res://editor/ui_theme.gd")
const Chuckchu = preload("res://core/chuckchu.gd")
const NormalGen = preload("res://editor/normal_gen.gd")
const SHADER = preload("res://editor/lit_preview.gdshader")

const DEFAULT_LIGHT := {"x": 12.0, "y": -40.0, "height": 25.0, "falloff": 70.0, "power": 2.5,
	"ambient": 0.15, "mask_mix": 1.0, "color": "ffffff"}

var main
var normal_images := {}   # image -> Image (map in use)
var mask_images := {}
var normal_tex := {}
var mask_tex := {}
var layer_normals := {}   # image -> Image painted in Aseprite (<layer>_n), cropped like the image
var layer_masks := {}
var preview := false      # "빛 보기" outside the light mode
var view := 0             # 0 final, 1 albedo, 2 normal, 3 mask
var follow := false
var _materials: Array = []


func cfg() -> Dictionary:
	var rig: Dictionary = main.rig
	if not rig.has("lighting") or typeof(rig["lighting"]) != TYPE_DICTIONARY:
		rig["lighting"] = {}
	var l: Dictionary = rig["lighting"]
	if not l.has("enabled"):
		l["enabled"] = false
	if not l.has("light"):
		l["light"] = DEFAULT_LIGHT.duplicate()
	for k in DEFAULT_LIGHT:
		if not l["light"].has(k):
			l["light"][k] = DEFAULT_LIGHT[k]
	if not l.has("parts"):
		l["parts"] = {}
	return l


func enabled() -> bool:
	return bool(cfg()["enabled"])


func active() -> bool:
	return enabled() and (main.mode == "light" or preview)


func part(image: String) -> Dictionary:
	var parts: Dictionary = cfg()["parts"]
	if not parts.has(image):
		parts[image] = NormalGen.default_settings("character")
		if layer_normals.has(image):
			parts[image]["source"] = "layer"
	return parts[image]


func reset() -> void:
	normal_images.clear()
	mask_images.clear()
	normal_tex.clear()
	mask_tex.clear()
	layer_normals.clear()
	layer_masks.clear()


# ---------------------------------------------------------------- maps

func regen(image: String) -> void:
	if not enabled() or not main.images.has(image):
		return
	var img: Image = main.images[image]
	var s := part(image)
	var normal: Image = null
	var mask: Image = null
	match s.get("source", "auto"):
		"off":
			pass
		"layer":
			normal = layer_normals.get(image)
			mask = layer_masks.get(image)
			if normal == null:
				normal = NormalGen.generate_normal(img, s)
			if mask == null and s.get("mask", true):
				mask = NormalGen.generate_mask(img, s)
		_:
			normal = NormalGen.generate_normal(img, s)
			if s.get("mask", true):
				mask = NormalGen.generate_mask(img, s)
	_store(normal_images, normal_tex, image, normal)
	_store(mask_images, mask_tex, image, mask)


func _store(imgs: Dictionary, texs: Dictionary, image: String, map: Image) -> void:
	if map == null:
		imgs.erase(image)
		texs.erase(image)
	else:
		imgs[image] = map
		texs[image] = ImageTexture.create_from_image(map)


func regen_all() -> void:
	normal_images.clear()
	mask_images.clear()
	normal_tex.clear()
	mask_tex.clear()
	if not enabled():
		return
	for image in main.rig["images"]:
		regen(image)


## Painted maps from Aseprite layers, cropped to the same rect as the image.
func set_layer_maps(image: String, normal: Image, mask: Image) -> bool:
	var changed := false
	for pair in [[layer_normals, normal], [layer_masks, mask]]:
		var store: Dictionary = pair[0]
		var map: Image = pair[1]
		var old: Image = store.get(image)
		if map == null:
			if old != null:
				store.erase(image)
				changed = true
		elif old == null or old.get_size() != map.get_size() or old.get_data() != map.get_data():
			store[image] = map
			changed = true
	var s := part(image)
	if normal != null and not s.get("layer_normal", false):
		s["source"] = "layer"  # first time a painted map shows up: use it
	s["layer_normal"] = normal != null
	s["layer_mask"] = mask != null
	return changed


# ---------------------------------------------------------------- preview

func apply(builder) -> void:
	_materials.clear()
	var on := active()
	RenderingServer.set_default_clear_color(Color("#1f232a") if on else Ui.c("stage"))
	if builder == null:
		return
	for sn in builder.att_nodes:
		var slot: Dictionary = Chuckchu.find_slot(main.rig, sn)
		for an in builder.att_nodes[sn]:
			var node: CanvasItem = builder.att_nodes[sn][an]
			if not on:
				node.material = null
				continue
			var image: String = slot["attachments"][an]["image"]
			var mat := ShaderMaterial.new()
			mat.shader = SHADER
			mat.set_shader_parameter("has_normal", normal_tex.has(image))
			mat.set_shader_parameter("has_mask", mask_tex.has(image))
			if normal_tex.has(image):
				mat.set_shader_parameter("normal_tex", normal_tex[image])
			if mask_tex.has(image):
				mat.set_shader_parameter("mask_tex", mask_tex[image])
			node.material = mat
			_materials.append(mat)
	update_uniforms()


func update_uniforms() -> void:
	var l: Dictionary = cfg()["light"]
	var col := Color(str(l["color"])).srgb_to_linear()
	for mat in _materials:
		mat.set_shader_parameter("light_pos", Vector2(l["x"], l["y"]))
		mat.set_shader_parameter("light_height", float(l["height"]))
		mat.set_shader_parameter("falloff", float(l["falloff"]))
		mat.set_shader_parameter("power", float(l["power"]))
		mat.set_shader_parameter("ambient", float(l["ambient"]))
		mat.set_shader_parameter("mask_mix", float(l["mask_mix"]))
		mat.set_shader_parameter("light_color", Vector3(col.r, col.g, col.b))
		mat.set_shader_parameter("view", view)


func light_pos() -> Vector2:
	var l: Dictionary = cfg()["light"]
	return Vector2(l["x"], l["y"])


func set_light_pos(p: Vector2) -> void:
	var l: Dictionary = cfg()["light"]
	l["x"] = snappedf(p.x, 0.5)
	l["y"] = snappedf(p.y, 0.5)
	update_uniforms()


# ---------------------------------------------------------------- files

## Writes maps next to the images and records them in `out` (the rig copy being saved).
func save_maps(dir: String, out: Dictionary) -> void:
	out["normals"] = {}
	out["masks"] = {}
	if not enabled():
		return
	for image in normal_images:
		var rel := "images/%s_n.png" % image
		normal_images[image].save_png(dir.path_join(rel))
		out["normals"][image] = rel
	for image in mask_images:
		var rel := "images/%s_m.png" % image
		mask_images[image].save_png(dir.path_join(rel))
		out["masks"][image] = rel


## After opening a file: painted maps come back from the saved PNGs, generated ones are rebuilt.
func load_maps(base: String) -> void:
	reset()
	var rig: Dictionary = main.rig
	for image in rig.get("normals", {}):
		if part(image).get("layer_normal", false):
			var p: String = base.path_join(rig["normals"][image])
			if FileAccess.file_exists(p):
				layer_normals[image] = _rgba(Image.load_from_file(p))
	for image in rig.get("masks", {}):
		if part(image).get("layer_mask", false):
			var p: String = base.path_join(rig["masks"][image])
			if FileAccess.file_exists(p):
				layer_masks[image] = _rgba(Image.load_from_file(p))
	regen_all()


static func _rgba(img: Image) -> Image:
	if img != null:
		img.convert(Image.FORMAT_RGBA8)
	return img
