## Command line mode, mainly for AI agents and scripts.
##   척추뼈.exe --headless -- guide        (AI work guide, built in from docs/AI_GUIDE.md)
##   척추뼈.exe --headless -- format       (file format spec, built in from docs/FORMAT.md)
##   척추뼈.exe --headless -- info <file.chuckchu> [anim]
##   척추뼈.exe --headless -- validate <file.chuckchu>
##   척추뼈.exe --headless -- fix <file.chuckchu>
##   척추뼈.exe -- render <file.chuckchu> [--anim NAME]... [--out DIR] [--scale N] [--bones]
## (render needs a window to draw, so do not pass --headless for it.)
extends Node

const Chuckchu = preload("res://core/chuckchu.gd")
const Builder = preload("res://core/chuckchu_builder.gd")
const Baker = preload("res://editor/baker.gd")
const Ui = preload("res://editor/ui_theme.gd")
const PreviewDraw = preload("res://editor/preview_draw.gd")

const COMMANDS := ["help", "guide", "format", "info", "validate", "fix", "render"]
const DOCS := {"guide": "res://docs/AI_GUIDE.md", "format": "res://docs/FORMAT.md"}

const HELP := """척추뼈 (Chuckchu) command line
AI agents: before editing a .chuckchu file, run 'guide' and read it all (how to work, coordinate
rules, animation recipes). 'format' prints the full file format spec.
  guide                    prints the AI work guide (Korean).
  format                   prints the .chuckchu file format spec (Korean).
  info <file.chuckchu> [anim]   rig summary (bones with global angles, slots, animation keys).
                           with [anim]: global angle + tip position of every bone on every frame.
  validate <file.chuckchu>      checks the file; exit code 1 if there are errors.
  fix <file.chuckchu>           rewrites the file in normalized form (types, key order, weights).
  render <file.chuckchu> [--anim NAME]... [--out DIR] [--scale N] [--bones]
                           draws each animation as a PNG strip (one cell per frame, label f0 f1 ...).
                           default out: <file folder>/_preview, default scale: auto.
Coordinates: pixels, y grows DOWN, rotation in degrees, + = clockwise on screen."""


func run(host: Node, args: PackedStringArray) -> int:
	var cmd := args[0]
	if DOCS.has(cmd):
		var text := FileAccess.get_file_as_string(DOCS[cmd])
		if text == "":
			printerr("%s is missing from this build" % DOCS[cmd])
			return 1
		print(text)
		return 0
	if cmd == "help" or args.size() < 2:
		print(HELP)
		return 0 if cmd == "help" else 2
	var path := args[1]
	if not FileAccess.file_exists(path):
		printerr("file not found: " + path)
		return 2
	match cmd:
		"info":
			return info(path, args[2] if args.size() > 2 else "")
		"validate":
			return validate(path)
		"fix":
			return fix(path)
		"render":
			var anims: Array = []
			var out := ""
			var scale := 0
			var bones := false
			var i := 2
			while i < args.size():
				match args[i]:
					"--anim":
						i += 1
						anims.append(args[i])
					"--out":
						i += 1
						out = args[i]
					"--scale":
						i += 1
						scale = int(args[i])
					"--bones":
						bones = true
				i += 1
			return await render(host, path, anims, out, scale, bones)
	return 2


# ================================================================ helpers

static func _f(v: float) -> String:
	var s := "%.2f" % v
	s = s.rstrip("0").rstrip(".")
	return "0" if s == "-0" else s


static func _dir_word(deg: float) -> String:
	var a := wrapf(deg, -180.0, 180.0)
	var words := ["right →", "down-right ↘", "down ↓", "down-left ↙", "left ←", "up-left ↖", "up ↑", "up-right ↗"]
	var idx := int(round(wrapf(a, 0.0, 360.0) / 45.0)) % 8
	return words[idx]


static func _load(path: String) -> Dictionary:
	var rig := Chuckchu.load_file(path)
	if rig.is_empty():
		printerr("cannot parse: " + path)
	return rig


# ================================================================ info

static func info(path: String, anim_name: String) -> int:
	var rig := _load(path)
	if rig.is_empty():
		return 1
	var out := PackedStringArray()
	out.append("%s   name=%s ppu=%s fps=%s" % [path.get_file(), rig["name"], _f(rig["ppu"]), _f(rig["fps"])])
	out.append("Coordinates: px, y DOWN, rot degrees, + = clockwise on screen. Keys hold ABSOLUTE local values.")
	out.append("")
	out.append("BONES (setup pose)   name | parent | local x,y rot len | global origin | global angle")
	var g := Chuckchu.compute_globals(rig)
	for b in _tree_order(rig):
		var bg: Transform2D = g[b["name"]]
		var ang := rad_to_deg(bg.get_rotation())
		var depth := 0
		var p: String = b["parent"]
		while p != "":
			depth += 1
			p = Chuckchu.find_bone(rig, p)["parent"]
		out.append("  %s%s | %s | %s,%s rot %s len %s | (%s,%s) | %s° %s" % ["  ".repeat(depth), b["name"],
			b["parent"] if b["parent"] != "" else "-", _f(b["x"]), _f(b["y"]), _f(b["rot"]), _f(b["length"]),
			_f(bg.origin.x), _f(bg.origin.y), _f(ang), _dir_word(ang)])
	out.append("")
	out.append("SLOTS (draw order, first = back)")
	var i := 0
	for s in rig["slots"]:
		var atts := PackedStringArray()
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			var t: String = a["type"]
			if t == "mesh":
				var used := {}
				for wl in a["weights"]:
					for pr in wl:
						used[pr[0]] = true
				t = "mesh %d verts, bones %s" % [int(a["verts"].size() / 2.0), ",".join(PackedStringArray(used.keys()))]
			atts.append("%s%s (%s)" % ["*" if an == s["attachment"] else "", an, t])
		out.append("  %d %s  bone=%s  attachments: %s" % [i, s["name"], s["bone"], ", ".join(atts)])
		i += 1
	out.append("  (* = visible in setup pose)")
	out.append("")
	out.append("ANIMATIONS")
	var fps := float(rig["fps"])
	for an in rig["animations"]:
		var a: Dictionary = rig["animations"][an]
		out.append("  %s: %d frames (%ss) loop=%s stepped=%s" % [an, Chuckchu.frame_count(rig, a), _f(a["length"]), a["loop"], a["stepped"]])
		for bn in a["bones"]:
			for prop in a["bones"][bn]:
				out.append("    %s.%s: %s" % [bn, prop, _keys_str(a["bones"][bn][prop], fps)])
		for sn in a["slots"]:
			for prop in a["slots"][sn]:
				out.append("    slot %s.%s: %s" % [sn, prop, _keys_str(a["slots"][sn][prop], fps)])
	if anim_name != "":
		if not rig["animations"].has(anim_name):
			printerr("no animation " + anim_name)
			return 1
		var a: Dictionary = rig["animations"][anim_name]
		var n := Chuckchu.frame_count(rig, a)
		out.append("")
		out.append("FRAMES of %s   bone: global angle / tip(x,y)" % anim_name)
		for f in n + 1:
			var pose := Chuckchu.sample_pose(rig, a, f / fps)
			var pg := Chuckchu.compute_globals(rig, pose["bones"])
			var parts := PackedStringArray()
			for b in rig["bones"]:
				var bg: Transform2D = pg[b["name"]]
				var tip := bg * Vector2(float(b["length"]), 0.0)
				parts.append("%s %s°/(%s,%s)" % [b["name"], _f(rad_to_deg(bg.get_rotation())), _f(tip.x), _f(tip.y)])
			out.append("  f%d: %s" % [f, "  ".join(parts)])
	print("\n".join(out))
	return 0


## Bones depth-first, so children are listed right under their parent.
static func _tree_order(rig: Dictionary) -> Array:
	var out: Array = []
	var visit := func(parent: String, self_ref: Callable) -> void:
		for b in rig["bones"]:
			if b["parent"] == parent:
				out.append(b)
				self_ref.call(b["name"], self_ref)
	visit.call("", visit)
	return out


static func _keys_str(keys: Array, fps: float) -> String:
	var parts := PackedStringArray()
	for k in keys:
		var v = k["v"]
		var vs := ""
		if v is Array:
			vs = "(%s,%s)" % [_f(v[0]), _f(v[1])]
		elif v is float or v is int:
			vs = _f(v)
		else:
			vs = "\"%s\"" % v
		parts.append("f%s=%s%s" % [_f(float(k["t"]) * fps), vs, "" if k["i"] == "linear" else " " + k["i"]])
	return " ".join(parts)


# ================================================================ validate / fix

static func validate(path: String) -> int:
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		print("ERROR  JSON line %d: %s" % [json.get_error_line(), json.get_error_message()])
		return 1
	var raw = json.data
	if typeof(raw) != TYPE_DICTIONARY:
		print("ERROR  top level must be an object")
		return 1
	var errors := PackedStringArray()
	var warns := PackedStringArray()
	var base := path.get_base_dir()

	var bone_names := {}
	for b in raw.get("bones", []):
		var n := str(b.get("name", ""))
		if n == "":
			errors.append("bone without name")
		elif bone_names.has(n):
			errors.append("duplicate bone name '%s'" % n)
		bone_names[n] = true
	for b in raw.get("bones", []):
		var p = b.get("parent", "")
		if p != null and str(p) != "" and not bone_names.has(str(p)):
			errors.append("bone '%s' has unknown parent '%s'" % [b.get("name"), p])
	var images: Dictionary = raw.get("images", {})
	for im in images:
		var p := base.path_join(str(images[im]))
		if not FileAccess.file_exists(p):
			errors.append("image '%s' file missing: %s" % [im, images[im]])
	var slot_atts := {}
	var slot_names := {}
	for s in raw.get("slots", []):
		var sn := str(s.get("name", ""))
		if slot_names.has(sn):
			errors.append("duplicate slot name '%s'" % sn)
		slot_names[sn] = true
		if not bone_names.has(str(s.get("bone", ""))):
			errors.append("slot '%s' uses unknown bone '%s'" % [sn, s.get("bone")])
		var atts: Dictionary = s.get("attachments", {})
		slot_atts[sn] = atts.keys()
		var vis = s.get("attachment", "")
		if vis != null and str(vis) != "" and not atts.has(str(vis)):
			errors.append("slot '%s' shows unknown attachment '%s'" % [sn, vis])
		for an in atts:
			var a: Dictionary = atts[an]
			if not images.has(str(a.get("image", ""))):
				errors.append("attachment %s/%s uses unknown image '%s'" % [sn, an, a.get("image")])
			if a.get("type", "sprite") == "mesh":
				var nv := int(a.get("verts", []).size() / 2.0)
				if a.get("weights", []).size() != nv:
					errors.append("mesh %s/%s: %d verts but %d weight lists" % [sn, an, nv, a.get("weights", []).size()])
				for ti in a.get("tris", []):
					if int(ti) >= nv:
						errors.append("mesh %s/%s: triangle index %d out of range" % [sn, an, int(ti)])
						break

	var fps := float(raw.get("fps", 12))
	var anims: Dictionary = raw.get("animations", {})
	for an in anims:
		var a: Dictionary = anims[an]
		var length := float(a.get("length", 0))
		if length <= 0.0:
			errors.append("animation '%s' has no length" % an)
		for bn in a.get("bones", {}):
			if not bone_names.has(bn):
				errors.append("animation '%s' animates unknown bone '%s'" % [an, bn])
				continue
			for prop in a["bones"][bn]:
				if not prop in Chuckchu.BONE_TRACKS:
					errors.append("animation '%s' bone '%s': unknown track '%s' (use rot/pos/scale/scale_x/scale_y)" % [an, bn, prop])
					continue
				_check_keys(an, bn, prop, a["bones"][bn][prop], length, fps, a.get("loop", true), errors, warns)
		for sn in a.get("slots", {}):
			if not slot_names.has(sn):
				errors.append("animation '%s' uses unknown slot '%s'" % [an, sn])
				continue
			for prop in a["slots"][sn]:
				if not prop in ["attachment", "order"]:
					errors.append("animation '%s' slot '%s': unknown track '%s' (use attachment/order)" % [an, sn, prop])
					continue
				for k in a["slots"][sn][prop]:
					if prop == "attachment" and k.get("v") != null and str(k.get("v")) != "" and not str(k.get("v")) in slot_atts[sn]:
						errors.append("animation '%s' slot '%s': unknown attachment '%s'" % [an, sn, k.get("v")])
				_check_keys(an, sn, prop, a["slots"][sn][prop], length, fps, false, errors, warns)

	for e in errors:
		print("ERROR  " + e)
	for w in warns:
		print("WARN   " + w)
	print("%s: %d errors, %d warnings" % [path.get_file(), errors.size(), warns.size()])
	return 1 if errors.size() > 0 else 0


static func _check_keys(an: String, item: String, prop: String, keys: Array, length: float, fps: float, loop: bool,
		errors: PackedStringArray, warns: PackedStringArray) -> void:
	var where := "animation '%s' %s.%s" % [an, item, prop]
	var prev = null
	var times := {}
	for k in keys:
		if typeof(k) != TYPE_DICTIONARY or not k.has("t") or not k.has("v"):
			errors.append(where + ": key needs t and v")
			return
		var t := float(k["t"])
		var i := str(k.get("i", "linear"))
		if not i in Chuckchu.INTERPS:
			errors.append(where + ": unknown interpolation '%s' (use linear/step/ease/curve)" % i)
		if t < -0.0001 or t > length + 0.0001:
			warns.append(where + ": key at %ss is outside 0..%ss" % [_f(t), _f(length)])
		var fr := t * fps
		if absf(fr - round(fr)) > 0.01:
			warns.append(where + ": key at %ss is not on a frame (frame %s)" % [_f(t), _f(fr)])
		if times.has(int(round(fr))):
			errors.append(where + ": two keys on frame %d" % int(round(fr)))
		times[int(round(fr))] = true
		var v = k["v"]
		if prop in ["pos", "scale"] and not (v is Array and v.size() == 2):
			errors.append(where + ": value must be [x, y]")
		if prop in ["rot", "scale_x", "scale_y"]:
			if not (v is float or v is int):
				errors.append(where + ": value must be a number (degrees)")
			elif prev != null and absf(float(v) - float(prev)) > 180.0:
				warns.append(where + ": %s° → %s° turns more than 180° between keys (spins the long way)" % [_f(prev), _f(v)])
			prev = v
	if loop and prop == "rot" and keys.size() > 1:
		var first := float(keys[0]["v"])
		var last_k: Dictionary = keys[keys.size() - 1]
		if absf(float(last_k["t"]) - length) < 0.001 and absf(float(last_k["v"]) - first) > 0.01:
			warns.append(where + ": loop ends at %s° but starts at %s° (visible pop)" % [_f(last_k["v"]), _f(first)])


static func fix(path: String) -> int:
	var rig := _load(path)
	if rig.is_empty():
		return 1
	var err := Chuckchu.save_file(rig, path)
	print("normalized: " + path if err == OK else "cannot write: " + path)
	return 0 if err == OK else 1


# ================================================================ render

func render(host: Node, path: String, anims: Array, out_dir: String, scale: int, show_bones: bool) -> int:
	var rig := _load(path)
	if rig.is_empty():
		return 1
	if anims.is_empty():
		anims = rig["animations"].keys()
	for an in anims:
		if not rig["animations"].has(an):
			printerr("no animation " + an)
			return 1
	if anims.is_empty():
		printerr("file has no animations")
		return 1
	if out_dir == "":
		out_dir = path.get_base_dir().path_join("_preview")
	DirAccess.make_dir_recursive_absolute(out_dir)

	# keep the window tiny while drawing
	var win := host.get_window()
	win.borderless = true
	win.size = Vector2i(64, 64)
	win.position = Vector2i(0, 0)

	var base := path.get_base_dir()
	var images := {}
	var textures := {}
	for n in rig["images"]:
		var p := Chuckchu.image_path(rig, n, base)
		if p != "" and FileAccess.file_exists(p):
			var img := Image.load_from_file(p)
			if img:
				img.convert(Image.FORMAT_RGBA8)
				images[n] = img
				textures[n] = ImageTexture.create_from_image(img)
	var tex_for := func(n: String) -> Texture2D: return textures.get(n)

	var fps := float(rig["fps"])
	var rest_g := Chuckchu.compute_globals(rig)
	var bounds := Rect2()
	var first := true
	for an in anims:
		var a: Dictionary = rig["animations"][an]
		for f in Baker._frames(rig, a):
			for p in Baker._pose_points(rig, images, Chuckchu.sample_pose(rig, a, f / fps), rest_g):
				if first:
					bounds = Rect2(p, Vector2.ZERO)
					first = false
				else:
					bounds = bounds.expand(p)
	bounds = bounds.expand(Vector2.ZERO)
	var x0 := floori(bounds.position.x) - 3
	var y0 := floori(bounds.position.y) - 3
	var cell := Vector2i(ceili(bounds.end.x) + 3 - x0, ceili(bounds.end.y) + 3 - y0)
	if scale <= 0:
		scale = clampi(roundi(160.0 / cell.y), 1, 8)
	var band := 18

	var vp := SubViewport.new()
	vp.disable_3d = true
	vp.size = Vector2i(cell.x * scale, cell.y * scale + band)
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(vp)
	var bg := ColorRect.new()
	bg.color = Ui.RENDER_BG
	bg.size = Vector2(vp.size)
	vp.add_child(bg)
	var holder := Node2D.new()
	holder.position = Vector2(-x0 * scale, -y0 * scale + band)
	holder.scale = Vector2(scale, scale)
	vp.add_child(holder)
	var b = Builder.new()
	holder.add_child(b.build(rig, tex_for))
	var overlay = PreviewDraw.new()
	overlay.rig = rig
	overlay.area = Rect2(x0, y0, cell.x, cell.y)
	overlay.show_bones = show_bones
	overlay.z_index = 4000
	holder.add_child(overlay)
	var label := Label.new()
	label.position = Vector2(4, 1)
	label.add_theme_color_override("font_color", Ui.RENDER_TEXT)
	label.add_theme_font_size_override("font_size", 12)
	vp.add_child(label)

	var gap := 4
	var w := vp.size.x
	var h := vp.size.y
	for an in anims:
		var a: Dictionary = rig["animations"][an]
		var nf: int = Baker._frames(rig, a)
		var strip := Image.create(nf * w + (nf - 1) * gap, h, false, Image.FORMAT_RGBA8)
		strip.fill(Color.WHITE)
		for f in nf:
			var pose := Chuckchu.sample_pose(rig, a, f / fps)
			b.apply_pose(pose)
			overlay.globals = Chuckchu.compute_globals(rig, pose["bones"])
			overlay.queue_redraw()
			label.text = "%s f%d" % [an, f]
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var img := vp.get_texture().get_image()
			img.convert(Image.FORMAT_RGBA8)
			strip.blit_rect(img, Rect2i(0, 0, w, h), Vector2i(f * (w + gap), 0))
		var file := out_dir.path_join("%s.png" % an)
		strip.save_png(file)
		print("rendered %s: %d frames, %dx%d px per frame (x%d) -> %s" % [an, nf, w, h, scale, file])
	vp.queue_free()
	return 0
