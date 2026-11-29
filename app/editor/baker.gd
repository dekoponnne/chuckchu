## Renders every animation frame at 1x into one sprite sheet (rows = animations) plus a JSON description.
extends RefCounted

const Chuckchu = preload("res://core/chuckchu.gd")
const Builder = preload("res://core/chuckchu_builder.gd")
const RigEdit = preload("res://editor/rig_edit.gd")


static func _frames(rig: Dictionary, anim: Dictionary) -> int:
	var n := Chuckchu.frame_count(rig, anim)
	return n if anim["loop"] else n + 1


static func _pose_points(rig: Dictionary, images: Dictionary, pose: Dictionary, rest_g: Dictionary) -> Array:
	var g := Chuckchu.compute_globals(rig, pose["bones"])
	var pts: Array = []
	for s in rig["slots"]:
		var an: String = pose["slots"][s["name"]]["attachment"]
		var a: Dictionary = s["attachments"].get(an, {})
		if a.is_empty():
			continue
		if a["type"] == "sprite":
			if not images.has(a["image"]):
				continue
			var sz := Vector2(images[a["image"]].get_size())
			var sg := RigEdit.sprite_global(rig, s, a, g)
			for c in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
				pts.append(sg * (c * sz))
		else:
			for p in Chuckchu.skin_mesh(a, s["bone"], rest_g, g):
				pts.append(p)
	return pts


## Returns a message for the user.
static func bake(host: Node, rig: Dictionary, tex_for: Callable, images: Dictionary, out_dir: String) -> String:
	var fps := float(rig["fps"])
	var rest_g := Chuckchu.compute_globals(rig)
	var names: Array = rig["animations"].keys()
	var bounds := Rect2()
	var first := true
	var max_frames := 1
	for an in names:
		var anim: Dictionary = rig["animations"][an]
		var nf := _frames(rig, anim)
		max_frames = maxi(max_frames, nf)
		for f in nf:
			for p in _pose_points(rig, images, Chuckchu.sample_pose(rig, anim, f / fps), rest_g):
				if first:
					bounds = Rect2(p, Vector2.ZERO)
					first = false
				else:
					bounds = bounds.expand(p)
	if first:
		return "그릴 이미지가 없습니다."
	var x0 := floori(bounds.position.x) - 1
	var y0 := floori(bounds.position.y) - 1
	var x1 := ceili(bounds.end.x) + 1
	var y1 := ceili(bounds.end.y) + 1
	var cell := Vector2i(x1 - x0, y1 - y0)

	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.size = cell
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(vp)
	var b = Builder.new()
	var root: Node2D = b.build(rig, tex_for)
	root.position = Vector2(-x0, -y0)
	vp.add_child(root)

	var sheet := Image.create(cell.x * max_frames, cell.y * names.size(), false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	var meta_anims: Array = []
	for row in names.size():
		var anim: Dictionary = rig["animations"][names[row]]
		var nf := _frames(rig, anim)
		for f in nf:
			b.apply_pose(Chuckchu.sample_pose(rig, anim, f / fps))
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var img := vp.get_texture().get_image()
			img.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, cell), Vector2i(f * cell.x, row * cell.y))
		meta_anims.append({"name": names[row], "row": row, "frames": nf, "loop": anim["loop"]})
	vp.queue_free()

	DirAccess.make_dir_recursive_absolute(out_dir)
	var base := RigEdit.clean_name(rig["name"]) + "_sheet"
	var png := out_dir.path_join(base + ".png")
	if sheet.save_png(png) != OK:
		return "저장하지 못했습니다: " + png
	var meta := {
		"image": base + ".png", "cell": [cell.x, cell.y],
		"origin": [-x0, -y0],
		"pivot": [float(-x0) / cell.x, 1.0 - float(-y0) / cell.y],
		"fps": fps, "animations": meta_anims,
	}
	var f := FileAccess.open(out_dir.path_join(base + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(meta, "\t", false))
	f.close()
	return "스프라이트시트를 저장했습니다.\n%s\n칸 크기 %d x %d px, 애니메이션 %d개 (줄 단위).\n캐릭터 원점(발밑)은 칸 안 (%d, %d) 픽셀입니다." % [png, cell.x, cell.y, names.size(), -x0, -y0]
