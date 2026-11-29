## Minimal reader for Aseprite files (.aseprite / .ase).
## Reads layers and cels and turns any layer at any frame into a full-canvas RGBA image.
## Supports RGBA, grayscale and indexed color modes, raw/compressed/linked cels, groups and
## layer/cel opacity. Blend modes other than normal and tilemap layers are not supported.
## Format reference: https://github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md
extends RefCounted

const LAYER_VISIBLE := 1
const LAYER_BACKGROUND := 8
const LAYER_REFERENCE := 64
const TYPE_NORMAL := 0
const TYPE_GROUP := 1
const TYPE_TILEMAP := 2


static func _s16(v: int) -> int:
	return v - 65536 if v >= 32768 else v


static func _string(f: FileAccess) -> String:
	var n := f.get_16()
	return f.get_buffer(n).get_string_from_utf8()


## Returns {"error": ""} or the document:
## {width, height, depth, frames: [{duration, cels: {layer_index: cel}}], layers: [...], tags: [...]}
static func read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"error": "파일을 열 수 없습니다"}
	f.big_endian = false
	f.get_32()  # file size
	if f.get_16() != 0xA5E0:
		return {"error": "Aseprite 파일이 아닙니다"}
	var frame_count := f.get_16()
	var doc := {"error": "", "width": f.get_16(), "height": f.get_16(), "depth": f.get_16(),
		"frames": [], "layers": [], "tags": [], "palette": []}
	var header_flags := f.get_32()
	doc["layer_opacity_valid"] = (header_flags & 1) != 0
	var has_uuid := (header_flags & 4) != 0
	f.get_16()  # speed (deprecated)
	f.get_32()
	f.get_32()
	doc["transparent_index"] = f.get_8()
	f.seek(128)
	var palette: Array = []
	palette.resize(256)
	palette.fill(Color(0, 0, 0, 1))

	for fi in frame_count:
		var frame_start := f.get_position()
		var frame_bytes := f.get_32()
		if f.get_16() != 0xF1FA:
			return {"error": "프레임 데이터가 손상되었습니다"}
		var old_chunks := f.get_16()
		var duration := f.get_16()
		f.get_16()
		var new_chunks := f.get_32()
		var chunks := new_chunks if new_chunks != 0 else old_chunks
		var frame := {"duration": duration, "cels": {}}
		for ci in chunks:
			var chunk_start := f.get_position()
			var chunk_size := f.get_32()
			var chunk_type := f.get_16()
			var chunk_end := chunk_start + chunk_size
			match chunk_type:
				0x2004:  # layer
					var layer := {"flags": f.get_16(), "type": f.get_16(), "level": f.get_16()}
					f.get_16()
					f.get_16()
					layer["blend"] = f.get_16()
					layer["opacity"] = f.get_8()
					f.get_buffer(3)
					layer["name"] = _string(f)
					layer["index"] = doc["layers"].size()
					doc["layers"].append(layer)
				0x2005:  # cel
					var cel := {"layer": f.get_16(), "x": _s16(f.get_16()), "y": _s16(f.get_16()),
						"opacity": f.get_8(), "kind": f.get_16()}
					f.get_16()  # z-index
					f.get_buffer(5)
					match cel["kind"]:
						0, 2:
							cel["w"] = f.get_16()
							cel["h"] = f.get_16()
							cel["data"] = f.get_buffer(chunk_end - f.get_position())
						1:
							cel["link"] = f.get_16()
					frame["cels"][cel["layer"]] = cel
				0x2019:  # palette
					var new_size := f.get_32()
					var first := f.get_32()
					var last := f.get_32()
					f.get_buffer(8)
					if new_size > palette.size():
						palette.resize(new_size)
					for i in range(first, last + 1):
						var flags := f.get_16()
						palette[i] = Color8(f.get_8(), f.get_8(), f.get_8(), f.get_8())
						if flags & 1:
							_string(f)
				0x0004, 0x0011:  # old palettes
					var packets := f.get_16()
					var idx := 0
					for p in packets:
						idx += f.get_8()
						var count := f.get_8()
						if count == 0:
							count = 256
						for i in count:
							var r := f.get_8()
							var g := f.get_8()
							var b := f.get_8()
							if chunk_type == 0x0011:
								r = r * 255 / 63
								g = g * 255 / 63
								b = b * 255 / 63
							if idx < palette.size():
								palette[idx] = Color8(r, g, b, 255)
							idx += 1
				0x2018:  # tags
					var n := f.get_16()
					f.get_buffer(8)
					for i in n:
						var from := f.get_16()
						var to := f.get_16()
						f.get_8()
						f.get_16()
						f.get_buffer(6)
						f.get_buffer(3)
						f.get_8()
						doc["tags"].append({"from": from, "to": to, "name": _string(f)})
			f.seek(chunk_end)
		doc["frames"].append(frame)
		f.seek(frame_start + frame_bytes)
	doc["palette"] = palette
	if has_uuid:
		pass  # UUIDs follow layer names; layers are read before them, nothing else needed
	_compute_visibility(doc)
	return doc


## Effective visibility (a layer inside a hidden group is hidden) and the group path for display.
static func _compute_visibility(doc: Dictionary) -> void:
	var stack: Array = []  # [level, visible, name]
	for layer in doc["layers"]:
		while stack.size() > 0 and stack[stack.size() - 1][0] >= layer["level"]:
			stack.pop_back()
		var parent_visible := true
		var path := PackedStringArray()
		for s in stack:
			parent_visible = parent_visible and s[1]
			path.append(s[2])
		var own: bool = (int(layer["flags"]) & LAYER_VISIBLE) != 0
		layer["visible"] = own and parent_visible
		layer["group_path"] = "/".join(path)
		if layer["type"] == TYPE_GROUP:
			stack.append([layer["level"], own and parent_visible, layer["name"]])


static func _find_cel(doc: Dictionary, layer_index: int, frame: int) -> Dictionary:
	var guard := 0
	while frame >= 0 and frame < doc["frames"].size() and guard < 64:
		var cel = doc["frames"][frame]["cels"].get(layer_index)
		if cel == null:
			return {}
		if cel["kind"] == 1:
			frame = cel["link"]
			guard += 1
			continue
		return cel
	return {}


## Full-canvas RGBA image of one layer at one frame (transparent where the layer is empty).
static func layer_image(doc: Dictionary, layer_index: int, frame: int) -> Image:
	var w: int = doc["width"]
	var h: int = doc["height"]
	var canvas := Image.create(w, h, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0, 0, 0, 0))
	var cel := _find_cel(doc, layer_index, frame)
	if cel.is_empty() or not cel.has("w"):
		return canvas
	var cw: int = cel["w"]
	var ch: int = cel["h"]
	var depth: int = doc["depth"]
	var bpp: int = depth / 8
	var raw: PackedByteArray = cel["data"]
	if cel["kind"] == 2:
		raw = raw.decompress(cw * ch * bpp, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() < cw * ch * bpp:
		return canvas
	var layer: Dictionary = doc["layers"][layer_index]
	var opacity := float(cel["opacity"]) / 255.0
	if doc["layer_opacity_valid"]:
		opacity *= float(layer["opacity"]) / 255.0
	var rgba := PackedByteArray()
	rgba.resize(cw * ch * 4)
	var pal: Array = doc["palette"]
	var tidx: int = doc["transparent_index"]
	var is_bg: bool = (int(layer["flags"]) & LAYER_BACKGROUND) != 0
	for i in cw * ch:
		var r := 0
		var g := 0
		var b := 0
		var a := 0
		match depth:
			32:
				r = raw[i * 4]
				g = raw[i * 4 + 1]
				b = raw[i * 4 + 2]
				a = raw[i * 4 + 3]
			16:
				r = raw[i * 2]
				g = r
				b = r
				a = raw[i * 2 + 1]
			8:
				var idx: int = raw[i]
				if idx == tidx and not is_bg:
					a = 0
				elif idx < pal.size():
					var c: Color = pal[idx]
					r = c.r8
					g = c.g8
					b = c.b8
					a = c.a8
		if opacity < 0.999:
			a = int(round(a * opacity))
		rgba[i * 4] = r
		rgba[i * 4 + 1] = g
		rgba[i * 4 + 2] = b
		rgba[i * 4 + 3] = a
	var cel_img := Image.create_from_data(cw, ch, false, Image.FORMAT_RGBA8, rgba)
	canvas.blit_rect(cel_img, Rect2i(0, 0, cw, ch), Vector2i(cel["x"], cel["y"]))
	return canvas
