## Imports 척추뼈 files (.chuckchu, older .pxb) as scenes:
##   Root(Node2D) > Skeleton(Skeleton2D) > Bone2D tree (+ Sprite2D parts), Polygon2D meshes, AnimationPlayer.
@tool
extends EditorImportPlugin

const Chuckchu = preload("chuckchu.gd")
const Builder = preload("chuckchu_builder.gd")


func _get_importer_name() -> String:
	return "chuckchu.scene"


func _get_visible_name() -> String:
	return "척추뼈 캐릭터 (.chuckchu)"


func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray(["chuckchu", "pxb"])


func _get_save_extension() -> String:
	return "scn"


func _get_resource_type() -> String:
	return "PackedScene"


func _get_preset_count() -> int:
	return 1


func _get_preset_name(_i: int) -> String:
	return "Default"


func _get_import_options(_path: String, _preset: int) -> Array[Dictionary]:
	return [
		{"name": "autoplay_first_animation", "default_value": true},
	]


func _get_option_visibility(_path: String, _option: StringName, _options: Dictionary) -> bool:
	return true


func _get_format_version() -> int:
	return 3  # bump to force re-import after importer changes


func _get_priority() -> float:
	return 1.0


func _get_import_order() -> int:
	return 100  # after textures


func _can_import_threaded() -> bool:
	return false


func _import(source_file: String, save_path: String, options: Dictionary, _platform_variants: Array[String], _gen_files: Array[String]) -> Error:
	var rig := Chuckchu.load_file(source_file)
	if rig.is_empty():
		push_error("척추뼈: cannot read " + source_file)
		return ERR_PARSE_ERROR
	var base := source_file.get_base_dir()
	var tex_for := func(image: String) -> Texture2D:
		var p := Chuckchu.image_path(rig, image, base)
		if p == "" or not ResourceLoader.exists(p):
			push_warning("척추뼈: missing image " + p)
			return null
		var tex: Texture2D = load(p)
		# normal map / light mask -> CanvasTexture so Light2D lights the part
		var np: String = base.path_join(rig.get("normals", {}).get(image, "")) if rig.get("normals", {}).has(image) else ""
		var mp: String = base.path_join(rig.get("masks", {}).get(image, "")) if rig.get("masks", {}).has(image) else ""
		if (np != "" and ResourceLoader.exists(np)) or (mp != "" and ResourceLoader.exists(mp)):
			var ct := CanvasTexture.new()
			ct.diffuse_texture = tex
			if np != "" and ResourceLoader.exists(np):
				ct.normal_texture = load(np)
			if mp != "" and ResourceLoader.exists(mp):
				ct.specular_texture = load(mp)  # light mask in the specular slot (Pixel Art Lighter convention)
			ct.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			return ct
		return tex
	var b = Builder.new()
	var root: Node2D = b.build(rig, tex_for)

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	var lib := AnimationLibrary.new()
	var fps := float(rig["fps"])
	var defaults := _setup_defaults(rig, b)
	for an in rig["animations"]:
		var anim := _make_animation(rig, rig["animations"][an], b, fps)
		_fill_missing(anim, defaults)
		lib.add_animation(an, anim)
	var reset := Animation.new()
	reset.length = 0.001
	_fill_missing(reset, defaults)
	lib.add_animation("RESET", reset)
	player.add_animation_library("", lib)
	if options.get("autoplay_first_animation", true) and rig["animations"].size() > 0:
		player.autoplay = rig["animations"].keys()[0]

	_set_owner(root, root)
	var scene := PackedScene.new()
	var err := scene.pack(root)
	root.free()
	if err != OK:
		return err
	return ResourceSaver.save(scene, "%s.%s" % [save_path, _get_save_extension()])


## Setup-pose value of every property that any animation touches: "node_path:property" -> [value, discrete].
## Animations that do not animate one of them get a constant key, so switching animations
## always returns untouched parts to the setup pose (same rule as the Chuckchu app).
func _setup_defaults(rig: Dictionary, b) -> Dictionary:
	var out := {}
	for an in rig["animations"]:
		var a: Dictionary = rig["animations"][an]
		for bn in a["bones"]:
			if not b.node_paths.has("bone:" + bn):
				continue
			var bone := Chuckchu.find_bone(rig, bn)
			for prop in a["bones"][bn]:
				var path: String = b.node_paths["bone:" + bn]
				match prop:
					"rot":
						out[path + ":rotation"] = [deg_to_rad(float(bone["rot"])), false]
					"pos":
						out[path + ":position"] = [Vector2(bone["x"], bone["y"]), false]
					"scale", "scale_x", "scale_y":
						if prop != "scale_y":
							out[path + ":scale:x"] = [float(bone["sx"]), false]
						if prop != "scale_x":
							out[path + ":scale:y"] = [float(bone["sy"]), false]
		for sn in a["slots"]:
			if not b.att_nodes.has(sn):
				continue
			var s := Chuckchu.find_slot(rig, sn)
			var idx := Chuckchu.slot_index(rig, sn)
			for att_name in b.att_nodes[sn]:
				var path: String = b.node_paths["att:" + sn + "/" + att_name]
				if a["slots"][sn].has("attachment"):
					out[path + ":visible"] = [att_name == s["attachment"], true]
				if a["slots"][sn].has("order"):
					out[path + ":z_index"] = [idx, true]
	return out


func _fill_missing(anim: Animation, defaults: Dictionary) -> void:
	for key in defaults:
		if anim.find_track(NodePath(key), Animation.TYPE_VALUE) >= 0:
			continue
		var t := _value_track(anim, key, defaults[key][1])
		anim.track_insert_key(t, 0.0, defaults[key][0], 0.0)


func _set_owner(node: Node, owner: Node) -> void:
	for c in node.get_children():
		c.owner = owner
		_set_owner(c, owner)


## transition per key: linear 1.0, ease -2.0 (in-out quad, same as Chuckchu.ease_inout), step 0.0 (hold).
## "curve" keys are linear here; _make_animation adds sampled points along the bezier.
static func _transition(interp: String) -> float:
	match interp:
		"step":
			return 0.0
		"ease":
			return -2.0
	return 1.0


func _make_animation(rig: Dictionary, a: Dictionary, b, fps: float) -> Animation:
	var anim := Animation.new()
	var length := float(a["length"])
	anim.length = length
	anim.loop_mode = Animation.LOOP_LINEAR if a["loop"] else Animation.LOOP_NONE
	anim.step = 1.0 / fps
	var stepped: bool = a["stepped"]
	var n := Chuckchu.frame_count(rig, a)

	for bn in a["bones"]:
		if not b.node_paths.has("bone:" + bn):
			continue
		var path: String = b.node_paths["bone:" + bn]
		var tr: Dictionary = a["bones"][bn]
		for prop in tr:
			var keys: Array = tr[prop]
			if keys.is_empty():
				continue
			# scale goes out as two tracks (scale:x / scale:y) so split X / Y keys and the
			# setup-pose fill never fight over the same property
			for out in _bone_outputs(prop):
				var t := _value_track(anim, path + ":" + out[0], stepped)
				var conv: Callable = out[1]
				if stepped:
					for f in n + 1:
						var v = Chuckchu.sample_keys(keys, f / fps, keys[0]["v"])
						anim.track_insert_key(t, f / fps, conv.call(v), 0.0)
				else:
					for ki in keys.size():
						var k: Dictionary = keys[ki]
						anim.track_insert_key(t, float(k["t"]), conv.call(k["v"]), _transition(k["i"]))
						# bezier curves have no Godot transition: add points every 1/60 s (linear between)
						if k["i"] == "curve" and ki + 1 < keys.size():
							var t1 := float(keys[ki + 1]["t"])
							var st := float(k["t"]) + 1.0 / 60.0
							while st < t1 - 0.004:
								anim.track_insert_key(t, st, conv.call(Chuckchu.sample_keys(keys, st, k["v"])), 1.0)
								st += 1.0 / 60.0

	for sn in a["slots"]:
		if not b.att_nodes.has(sn):
			continue
		var tr: Dictionary = a["slots"][sn]
		for att_name in b.att_nodes[sn]:
			var path: String = b.node_paths["att:" + sn + "/" + att_name]
			if tr.has("attachment") and tr["attachment"].size() > 0:
				var t := _value_track(anim, path + ":visible", true)
				for k in _discrete_keys(rig, a, tr["attachment"], fps, n):
					anim.track_insert_key(t, k[0], k[1] == att_name, 0.0)
			if tr.has("order") and tr["order"].size() > 0:
				var t := _value_track(anim, path + ":z_index", true)
				for k in _discrete_keys(rig, a, tr["order"], fps, n):
					anim.track_insert_key(t, k[0], int(k[1]), 0.0)
	return anim


func _value_track(anim: Animation, path: String, discrete: bool) -> int:
	var t := anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(t, NodePath(path))
	anim.track_set_interpolation_type(t, Animation.INTERPOLATION_LINEAR)
	anim.track_set_interpolation_loop_wrap(t, false)
	anim.value_track_set_update_mode(t, Animation.UPDATE_DISCRETE if discrete else Animation.UPDATE_CONTINUOUS)
	return t


func _discrete_keys(rig: Dictionary, a: Dictionary, keys: Array, fps: float, n: int) -> Array:
	var out: Array = []
	if a["stepped"]:
		for f in n + 1:
			out.append([f / fps, Chuckchu.sample_keys(keys, f / fps, keys[0]["v"], true)])
	else:
		for k in keys:
			out.append([float(k["t"]), k["v"]])
	return out


## Godot property (path suffix) + value converter for each output track of a Chuckchu bone track.
static func _bone_outputs(prop: String) -> Array:
	match prop:
		"rot":
			return [["rotation", func(v): return deg_to_rad(float(v))]]
		"pos":
			return [["position", func(v): return Vector2(float(v[0]), float(v[1]))]]
		"scale":
			return [["scale:x", func(v): return float(v[0])], ["scale:y", func(v): return float(v[1])]]
		"scale_x":
			return [["scale:x", func(v): return float(v)]]
		"scale_y":
			return [["scale:y", func(v): return float(v)]]
	return []


static func _convert(prop: String, v):
	match prop:
		"rot":
			return deg_to_rad(float(v))
		"pos":
			return Vector2(float(v[0]), float(v[1]))
		"scale":
			return Vector2(float(v[0]), float(v[1]))
	return v
