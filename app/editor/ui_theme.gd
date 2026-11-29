## Pro-tool theme for 척추뼈: flat panels joined by 1px seams, small radii, one accent colour.
## Three palettes share one layout. The user picks one under 보기 > 색 테마; "mid" is the default.
## Icons are drawn in code (white) and tinted by the theme, so nothing depends on Godot's editor look.
extends RefCounted

const ORDER := ["mid", "graphite", "drafting"]
const NAMES := {"mid": "중간 회색 (기본)", "graphite": "흑연", "drafting": "제도판"}
const SETTINGS_PATH := "user://settings.cfg"

## Fixed colours for the command line renderer (its PNGs are read by people and AIs, keep them light).
const RENDER_BG := Color("#E4E7EB")
const RENDER_TEXT := Color("#333D4B")
const RENDER_BONE := Color("#3182F6")
const RENDER_JOINT := Color("#FF8A00")

## Colours a user can give to bones / images in the outline (right-click or the properties panel).
const ITEM_COLORS := [
	["빨강", "#D9534F"], ["주황", "#E8913A"], ["노랑", "#C4A62A"], ["초록", "#5DB85C"], ["청록", "#3BAFA2"],
	["파랑", "#4A8FE0"], ["보라", "#9B6FD6"], ["분홍", "#D67AB8"], ["회색", "#8A8F98"],
]

static var current := "mid"
static var C: Dictionary = {}
static var _font_file: Font = null


static func _palette(n: String) -> Dictionary:
	match n:
		"graphite":
			var acc := Color("#4F86F7")
			return {
				"light": false,
				"app": Color("#0E0F12"), "top": Color("#18191D"), "panel": Color("#1B1C20"),
				"ctl": Color("#26282E"), "ctl_hover": Color("#2E3037"), "ctl_press": Color("#363942"),
				"field": Color("#141518"), "field_border": Color("#2A2C33"), "line": Color("#2A2C32"),
				"text": Color("#D9DBE0"), "strong": Color("#F2F3F5"), "sub": Color("#8E929C"), "mute": Color("#5C606A"),
				"accent": acc, "accent_hover": Color("#6597FF"), "accent_press": Color("#3F74E0"), "on_accent": Color("#FFFFFF"),
				"sel": Color(acc, 0.20), "sel_text": Color("#CFDDFF"), "mode_on": Color("#3A3D45"),
				"key": Color("#F0B03F"), "key_ease": Color("#5FD0A0"), "key_step": Color("#E77B6B"), "key_curve": Color("#B48CFF"),
				"stage": Color("#121316"), "grid": Color(1, 1, 1, 0.045), "grid_major": Color(1, 1, 1, 0.085), "axis": Color(1, 1, 1, 0.2),
				"bone": Color("#8FB2FF"), "bone_sel": Color("#FFFFFF"), "bone_paint": Color("#FF6B6B"),
				"tl_alt": Color(1, 1, 1, 0.014), "tl_out": Color("#16171A"), "tl_cur": Color(acc, 0.12), "tl_selrow": Color(acc, 0.07),
				"cellline": Color("#232429"), "endline": Color("#4A4D56"), "playhead": acc, "on_playhead": Color("#FFFFFF"),
				"danger": Color("#E77B6B"), "danger_tint": Color(Color("#E77B6B"), 0.14),
				"tooltip": Color("#2A2C32"), "tooltip_text": Color("#F2F3F5"), "popup": Color("#24262B"), "slot_text": Color("#C3C6CD"), "bone_text": Color("#8FB2FF"),
			}
		"drafting":
			var acc := Color("#2457F5")
			return {
				"light": true,
				"app": Color("#DFE2E7"), "top": Color("#FFFFFF"), "panel": Color("#FFFFFF"),
				"ctl": Color("#F1F2F5"), "ctl_hover": Color("#E7E9ED"), "ctl_press": Color("#DDE0E5"),
				"field": Color("#FFFFFF"), "field_border": Color("#DCDFE4"), "line": Color("#E6E8EC"),
				"text": Color("#2A2E36"), "strong": Color("#111318"), "sub": Color("#6A707C"), "mute": Color("#A2A7B0"),
				"accent": acc, "accent_hover": Color("#1C49D8"), "accent_press": Color("#173DB8"), "on_accent": Color("#FFFFFF"),
				"sel": Color("#EAF0FF"), "sel_text": Color("#1A47D6"), "mode_on": Color("#FFFFFF"),
				"key": acc, "key_ease": Color("#0E9F6E"), "key_step": Color("#E0761A"), "key_curve": Color("#8A4FE0"),
				"stage": Color("#F6F7F9"), "grid": Color(acc, 0.07), "grid_major": Color(acc, 0.14), "axis": Color(acc, 0.35),
				"bone": acc, "bone_sel": Color("#E5484D"), "bone_paint": Color("#E5484D"),
				"tl_alt": Color(0, 0, 0, 0.018), "tl_out": Color("#F6F7F9"), "tl_cur": Color(Color("#E5484D"), 0.06), "tl_selrow": Color("#F5F8FF"),
				"cellline": Color("#EFF1F4"), "endline": Color("#A2A7B0"), "playhead": Color("#E5484D"), "on_playhead": Color("#FFFFFF"),
				"danger": Color("#E5484D"), "danger_tint": Color("#FDECEC"),
				"tooltip": Color("#1F2329"), "tooltip_text": Color("#FFFFFF"), "popup": Color("#FFFFFF"), "slot_text": Color("#3A3F48"), "bone_text": Color("#2457F5"),
			}
		_:
			var acc := Color("#E9A23B")
			return {
				"light": false,
				"app": Color("#2B2D31"), "top": Color("#3A3C41"), "panel": Color("#3E4045"),
				"ctl": Color("#4B4E54"), "ctl_hover": Color("#55585F"), "ctl_press": Color("#5F626A"),
				"field": Color("#34363A"), "field_border": Color("#2E3034"), "line": Color("#34363B"),
				"text": Color("#E4E5E8"), "strong": Color("#FFFFFF"), "sub": Color("#A9ACB3"), "mute": Color("#7D8088"),
				"accent": acc, "accent_hover": Color("#F2B259"), "accent_press": Color("#D48F2C"), "on_accent": Color("#222326"),
				"sel": Color(acc, 0.22), "sel_text": Color("#FFD9A0"), "mode_on": Color("#5A5D64"),
				"key": acc, "key_ease": Color("#6FD3A8"), "key_step": Color("#F07F6D"), "key_curve": Color("#C3A2FF"),
				"stage": Color("#74767B"), "grid": Color(0, 0, 0, 0.09), "grid_major": Color(0, 0, 0, 0.17), "axis": Color(0, 0, 0, 0.34),
				"bone": Color("#9EC1FF"), "bone_sel": Color("#FFD27A"), "bone_paint": Color("#FF6B6B"),
				"tl_alt": Color(1, 1, 1, 0.018), "tl_out": Color("#36383C"), "tl_cur": Color(acc, 0.12), "tl_selrow": Color(acc, 0.07),
				"cellline": Color("#393B40"), "endline": Color("#6A6D74"), "playhead": acc, "on_playhead": Color("#222326"),
				"danger": Color("#F07F6D"), "danger_tint": Color(Color("#F07F6D"), 0.16),
				"tooltip": Color("#1F2023"), "tooltip_text": Color("#EDEEF0"), "popup": Color("#46494F"), "slot_text": Color("#D6D8DC"), "bone_text": Color("#A9CBFF"),
			}


static func use(n: String) -> void:
	current = n if n in ORDER else "mid"
	C = _palette(current)


static func load_saved() -> void:
	var cf := ConfigFile.new()
	var n := "mid"
	if cf.load(SETTINGS_PATH) == OK:
		n = str(cf.get_value("ui", "theme", "mid"))
	use(n)


static func save_choice() -> void:
	var cf := ConfigFile.new()
	cf.load(SETTINGS_PATH)
	cf.set_value("ui", "theme", current)
	cf.save(SETTINGS_PATH)


static func c(key: String) -> Color:
	if C.is_empty():
		use(current)
	return C[key]


# ---------------------------------------------------------------- fonts

## Pixel font: Galmuri Mono 11 (bundled). Its pixel grid is 1/12 em, so FS must stay a multiple of 12
## for crisp glyphs. One size everywhere; hierarchy comes from colour, not weight.
static var FS := 12


static func font(_weight: int = 400) -> Font:
	if _font_file == null and ResourceLoader.exists("res://fonts/GalmuriMono11.ttf"):
		var f: FontFile = load("res://fonts/GalmuriMono11.ttf")
		f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		f.hinting = TextServer.HINTING_NONE
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		f.generate_mipmaps = false
		f.multichannel_signed_distance_field = false
		f.fallbacks = []
		_font_file = f
	if _font_file == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["GalmuriMono11", "Galmuri Mono 11", "Malgun Gothic"])
		sf.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		return sf
	return _font_file


# ---------------------------------------------------------------- styleboxes

static func sb(bg: Color, radius: int = 4, px: float = 10, py: float = 5) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = px
	s.content_margin_right = px
	s.content_margin_top = py
	s.content_margin_bottom = py
	s.anti_aliasing = radius > 0
	return s


static func bordered(bg: Color, border: Color, radius: int = 4, px: float = 8, py: float = 4, width: int = 1) -> StyleBoxFlat:
	var s := sb(bg, radius, px, py)
	s.border_color = border
	s.set_border_width_all(width)
	return s


## Flat panel with a 1px line on chosen sides (used for header strips).
static func strip(bg: Color, line: Color, bottom: bool = true, px: float = 8, py: float = 0) -> StyleBoxFlat:
	var s := sb(bg, 0, px, py)
	if bottom:
		s.border_width_bottom = 1
	else:
		s.border_width_top = 1
	s.border_color = line
	return s


static func vline() -> StyleBoxLine:
	var s := StyleBoxLine.new()
	s.vertical = true
	s.color = c("line")
	s.thickness = 1
	s.grow_begin = -5
	s.grow_end = -5
	return s


static func hline() -> StyleBoxLine:
	var s := StyleBoxLine.new()
	s.color = c("line")
	s.thickness = 1
	return s


# ---------------------------------------------------------------- icons

static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Points along an arc in a 0..1 box (angles in degrees, y down).
static func arc(center: Vector2, r: float, from_deg: float, to_deg: float, steps: int = 16) -> Array:
	var out: Array = []
	for i in steps + 1:
		var a := deg_to_rad(lerpf(from_deg, to_deg, float(i) / steps))
		out.append(center + Vector2(cos(a), sin(a)) * r)
	return out


static func circle(center: Vector2, r: float) -> Array:
	return arc(center, r, 0, 360, 20)


## Rasterises a white icon. shapes: {"l": [pts], "w": width} strokes, {"f": [pts]} filled polygons,
## {"d": [center, r]} filled dots. Coordinates are in a 0..1 box.
static func icon(size: int, shapes: Array, col: Color = Color.WHITE) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(col, 0))
	const SS := 3
	for y in size:
		for x in size:
			var cov := 0.0
			for sy in SS:
				for sx in SS:
					var p := Vector2(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS) / size
					var hit := false
					for sh in shapes:
						if sh.has("l"):
							var pts: Array = sh["l"]
							var half: float = sh.get("w", 0.08) * 0.5
							for i in pts.size() - 1:
								if _seg_dist(p, pts[i], pts[i + 1]) <= half:
									hit = true
									break
						elif sh.has("f"):
							hit = Geometry2D.is_point_in_polygon(p, PackedVector2Array(sh["f"]))
						elif sh.has("d"):
							hit = p.distance_to(sh["d"][0]) <= sh["d"][1]
						if hit:
							break
					if hit:
						cov += 1.0
			if cov > 0.0:
				img.set_pixel(x, y, Color(col, col.a * cov / (SS * SS)))
	return ImageTexture.create_from_image(img)


static var _icons := {}

## Named white icons (tinted by the theme or by modulate). Cached per size.
static func ico(n: String, size: int = 16) -> ImageTexture:
	var key := "%s@%d" % [n, size]
	if _icons.has(key):
		return _icons[key]
	var w := 0.085
	var s: Array = []
	match n:
		"rotate":
			s = [{"l": arc(Vector2(0.5, 0.52), 0.32, -40, 250), "w": w}, {"f": [Vector2(0.86, 0.12), Vector2(0.86, 0.42), Vector2(0.58, 0.32)]}]
		"move":
			s = [{"l": [Vector2(0.5, 0.1), Vector2(0.5, 0.9)], "w": w}, {"l": [Vector2(0.1, 0.5), Vector2(0.9, 0.5)], "w": w},
				{"f": [Vector2(0.5, 0.04), Vector2(0.64, 0.2), Vector2(0.36, 0.2)]}, {"f": [Vector2(0.5, 0.96), Vector2(0.64, 0.8), Vector2(0.36, 0.8)]},
				{"f": [Vector2(0.04, 0.5), Vector2(0.2, 0.36), Vector2(0.2, 0.64)]}, {"f": [Vector2(0.96, 0.5), Vector2(0.8, 0.36), Vector2(0.8, 0.64)]}]
		"scale":
			s = [{"l": [Vector2(0.14, 0.42), Vector2(0.14, 0.86), Vector2(0.58, 0.86), Vector2(0.58, 0.42), Vector2(0.14, 0.42)], "w": w},
				{"l": [Vector2(0.5, 0.14), Vector2(0.86, 0.14), Vector2(0.86, 0.5)], "w": w}, {"l": [Vector2(0.86, 0.14), Vector2(0.48, 0.52)], "w": w}]
		"snap":  # magnet
			s = [{"l": [Vector2(0.22, 0.14), Vector2(0.22, 0.52)] + arc(Vector2(0.5, 0.52), 0.28, 180, 0) + [Vector2(0.78, 0.14)], "w": w * 1.6},
				{"f": [Vector2(0.12, 0.1), Vector2(0.32, 0.1), Vector2(0.32, 0.26), Vector2(0.12, 0.26)]},
				{"f": [Vector2(0.68, 0.1), Vector2(0.88, 0.1), Vector2(0.88, 0.26), Vector2(0.68, 0.26)]}]
		"bone":
			s = [{"l": [Vector2(0.3, 0.7), Vector2(0.7, 0.3)], "w": w}, {"l": circle(Vector2(0.24, 0.76), 0.12), "w": w}, {"l": circle(Vector2(0.76, 0.24), 0.12), "w": w}]
		"ik":
			s = [{"l": [Vector2(0.16, 0.84), Vector2(0.44, 0.46), Vector2(0.8, 0.6)], "w": w},
				{"d": [Vector2(0.16, 0.84), 0.09]}, {"d": [Vector2(0.44, 0.46), 0.09]}, {"l": circle(Vector2(0.8, 0.6), 0.12), "w": w}]
		"weight":
			s = [{"l": [Vector2(0.2, 0.86), Vector2(0.26, 0.66), Vector2(0.7, 0.16), Vector2(0.86, 0.3), Vector2(0.38, 0.78), Vector2(0.2, 0.86)], "w": w},
				{"f": [Vector2(0.2, 0.86), Vector2(0.26, 0.66), Vector2(0.38, 0.78)]}]
		"undo":
			s = [{"l": arc(Vector2(0.56, 0.58), 0.28, 270, 450), "w": w}, {"l": [Vector2(0.56, 0.3), Vector2(0.2, 0.3)], "w": w},
				{"f": [Vector2(0.08, 0.3), Vector2(0.3, 0.12), Vector2(0.3, 0.48)]}]
		"redo":
			s = [{"l": arc(Vector2(0.44, 0.58), 0.28, 90, 270), "w": w}, {"l": [Vector2(0.44, 0.3), Vector2(0.8, 0.3)], "w": w},
				{"f": [Vector2(0.92, 0.3), Vector2(0.7, 0.12), Vector2(0.7, 0.48)]}]
		"plus":
			s = [{"l": [Vector2(0.5, 0.18), Vector2(0.5, 0.82)], "w": w}, {"l": [Vector2(0.18, 0.5), Vector2(0.82, 0.5)], "w": w}]
		"export":
			s = [{"l": [Vector2(0.5, 0.66), Vector2(0.5, 0.14)], "w": w}, {"l": [Vector2(0.28, 0.36), Vector2(0.5, 0.14), Vector2(0.72, 0.36)], "w": w},
				{"l": [Vector2(0.16, 0.62), Vector2(0.16, 0.86), Vector2(0.84, 0.86), Vector2(0.84, 0.62)], "w": w}]
		"grid":
			s = [{"l": [Vector2(0.1, 0.36), Vector2(0.9, 0.36)], "w": w}, {"l": [Vector2(0.1, 0.64), Vector2(0.9, 0.64)], "w": w},
				{"l": [Vector2(0.36, 0.1), Vector2(0.36, 0.9)], "w": w}, {"l": [Vector2(0.64, 0.1), Vector2(0.64, 0.9)], "w": w}]
		"sun":
			s = [{"l": circle(Vector2(0.5, 0.5), 0.17), "w": w}]
			for i in 8:
				var d := Vector2.from_angle(i * TAU / 8.0)
				s.append({"l": [Vector2(0.5, 0.5) + d * 0.3, Vector2(0.5, 0.5) + d * 0.42], "w": w})
		"onion":
			s = [{"l": circle(Vector2(0.38, 0.5), 0.24), "w": w}, {"l": circle(Vector2(0.62, 0.5), 0.24), "w": w}]
		"fit":
			s = [{"l": [Vector2(0.14, 0.36), Vector2(0.14, 0.14), Vector2(0.36, 0.14)], "w": w}, {"l": [Vector2(0.64, 0.14), Vector2(0.86, 0.14), Vector2(0.86, 0.36)], "w": w},
				{"l": [Vector2(0.86, 0.64), Vector2(0.86, 0.86), Vector2(0.64, 0.86)], "w": w}, {"l": [Vector2(0.36, 0.86), Vector2(0.14, 0.86), Vector2(0.14, 0.64)], "w": w}]
		"first":
			s = [{"l": [Vector2(0.24, 0.2), Vector2(0.24, 0.8)], "w": w * 1.1}, {"f": [Vector2(0.8, 0.2), Vector2(0.8, 0.8), Vector2(0.34, 0.5)]}]
		"prev":
			s = [{"f": [Vector2(0.72, 0.2), Vector2(0.72, 0.8), Vector2(0.28, 0.5)]}]
		"play":
			s = [{"f": [Vector2(0.28, 0.16), Vector2(0.28, 0.84), Vector2(0.84, 0.5)]}]
		"pause":
			s = [{"f": [Vector2(0.26, 0.18), Vector2(0.42, 0.18), Vector2(0.42, 0.82), Vector2(0.26, 0.82)]}, {"f": [Vector2(0.58, 0.18), Vector2(0.74, 0.18), Vector2(0.74, 0.82), Vector2(0.58, 0.82)]}]
		"next":
			s = [{"f": [Vector2(0.28, 0.2), Vector2(0.28, 0.8), Vector2(0.72, 0.5)]}]
		"last":
			s = [{"l": [Vector2(0.76, 0.2), Vector2(0.76, 0.8)], "w": w * 1.1}, {"f": [Vector2(0.2, 0.2), Vector2(0.2, 0.8), Vector2(0.66, 0.5)]}]
		"more":
			s = [{"d": [Vector2(0.22, 0.5), 0.075]}, {"d": [Vector2(0.5, 0.5), 0.075]}, {"d": [Vector2(0.78, 0.5), 0.075]}]
		"chev":
			s = [{"l": [Vector2(0.3, 0.4), Vector2(0.5, 0.6), Vector2(0.7, 0.4)], "w": w * 1.1}]
		"chev_r":
			s = [{"l": [Vector2(0.4, 0.3), Vector2(0.6, 0.5), Vector2(0.4, 0.7)], "w": w * 1.1}]
		"chev_l":
			s = [{"l": [Vector2(0.6, 0.3), Vector2(0.4, 0.5), Vector2(0.6, 0.7)], "w": w * 1.1}]
		"up":
			s = [{"l": [Vector2(0.32, 0.6), Vector2(0.5, 0.42), Vector2(0.68, 0.6)], "w": w * 1.1}]
		"close":
			s = [{"l": [Vector2(0.3, 0.3), Vector2(0.7, 0.7)], "w": w}, {"l": [Vector2(0.7, 0.3), Vector2(0.3, 0.7)], "w": w}]
		"bone_item":
			s = [{"l": [Vector2(0.5, 0.18), Vector2(0.82, 0.5), Vector2(0.5, 0.82), Vector2(0.18, 0.5), Vector2(0.5, 0.18)], "w": 0.13}]
		"image_item":
			s = [{"f": [Vector2(0.2, 0.2), Vector2(0.8, 0.2), Vector2(0.8, 0.8), Vector2(0.2, 0.8)]}]
		"eye":
			s = [{"l": arc(Vector2(0.5, 0.675), 0.455, 202.6, 337.4, 14), "w": w}, {"l": arc(Vector2(0.5, 0.325), 0.455, 22.6, 157.4, 14), "w": w},
				{"d": [Vector2(0.5, 0.5), 0.14]}]
		"eye_off":
			s = [{"l": arc(Vector2(0.5, 0.325), 0.455, 22.6, 157.4, 14), "w": w}]
			for ang in [55.0, 90.0, 125.0]:
				var d := Vector2.from_angle(deg_to_rad(ang))
				s.append({"l": [Vector2(0.5, 0.325) + d * 0.455, Vector2(0.5, 0.325) + d * 0.6], "w": w})
		"lock":
			s = [{"l": [Vector2(0.32, 0.46), Vector2(0.32, 0.32)] + arc(Vector2(0.5, 0.32), 0.18, 180, 360) + [Vector2(0.68, 0.46)], "w": w},
				{"f": [Vector2(0.2, 0.46), Vector2(0.8, 0.46), Vector2(0.8, 0.88), Vector2(0.2, 0.88)]}]
		"lock_open":
			s = [{"l": [Vector2(0.32, 0.46), Vector2(0.32, 0.32)] + arc(Vector2(0.5, 0.32), 0.18, 180, 360) + [Vector2(0.68, 0.36)], "w": w},
				{"l": [Vector2(0.2, 0.46), Vector2(0.8, 0.46), Vector2(0.8, 0.88), Vector2(0.2, 0.88), Vector2(0.2, 0.46)], "w": w}]
		"key":
			s = [{"f": [Vector2(0.5, 0.12), Vector2(0.88, 0.5), Vector2(0.5, 0.88), Vector2(0.12, 0.5)]}]
	var tex := icon(size, s)
	_icons[key] = tex
	return tex


static func check_box(size: int, fill: Color, border: Color, check: bool) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := size * 0.2
	for y in size:
		for x in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var q := (p - Vector2(size, size) * 0.5).abs() - Vector2(size * 0.5 - 1.0 - r, size * 0.5 - 1.0 - r)
			var dist := Vector2(maxf(q.x, 0), maxf(q.y, 0)).length() + minf(maxf(q.x, q.y), 0.0) - r
			var a := clampf(0.5 - dist, 0.0, 1.0)
			if a <= 0.0:
				continue
			var col := fill
			if dist > -1.3 and border.a > 0.0:
				col = border
			img.set_pixel(x, y, Color(col, a * col.a))
	if check:
		var ck := icon(size, [{"l": [Vector2(0.27, 0.52), Vector2(0.44, 0.68), Vector2(0.74, 0.35)], "w": 0.13}], c("on_accent")).get_image()
		img.blend_rect(ck, Rect2i(0, 0, size, size), Vector2i.ZERO)
	return ImageTexture.create_from_image(img)


static func swatch(hex: String, size: int = 12) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(hex))
	return ImageTexture.create_from_image(img)


static func empty_icon() -> ImageTexture:
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- theme

static func make() -> Theme:
	if C.is_empty():
		use(current)
	var t := Theme.new()
	t.default_font = font(400)
	t.default_font_size = FS
	var bold := font(700)
	var semibold := font(600)
	var medium := font(500)

	# labels
	t.set_color("font_color", "Label", c("text"))
	_label(t, "TitleLabel", semibold, FS, c("strong"))
	_label(t, "SectionLabel", semibold, FS, c("strong"))
	_label(t, "SubLabel", null, FS, c("sub"))
	_label(t, "MuteLabel", null, FS, c("mute"))
	_label(t, "HintLabel", medium, FS, c("sel_text") if not bool(C.get("light", false)) else c("accent"))
	_label(t, "KeyLabel", medium, FS, c("key"))
	_label(t, "PillLabel", null, FS, c("sub"))
	t.set_stylebox("normal", "PillLabel", sb(c("ctl"), 3, 6, 1))

	# buttons
	for type in ["Button", "MenuButton", "OptionButton"]:
		_button_styles(t, type, c("ctl"), c("ctl_hover"), c("ctl_press"), c("text"), c("strong"))
		t.set_font("font", type, medium)
	t.set_icon("arrow", "OptionButton", ico("chev", 14))
	t.set_color("icon_normal_color", "OptionButton", c("sub"))
	t.set_constant("arrow_margin", "OptionButton", 6)
	_button_variation(t, "PrimaryButton", c("accent"), c("accent_hover"), c("accent_press"), c("on_accent"), c("on_accent"))
	t.set_font("font", "PrimaryButton", semibold)
	_button_variation(t, "TintButton", c("sel"), Color(c("accent"), 0.3), Color(c("accent"), 0.36), c("sel_text"), c("sel_text"))
	_button_variation(t, "GhostButton", Color(0, 0, 0, 0), c("ctl"), c("ctl_hover"), c("sub"), c("strong"))
	_button_variation(t, "DangerButton", c("danger_tint"), Color(c("danger"), 0.24), Color(c("danger"), 0.3), c("danger"), c("danger"))
	_button_variation(t, "MenuItem", Color(0, 0, 0, 0), c("ctl"), c("ctl_hover"), c("sub"), c("strong"), 8, 4)
	_button_variation(t, "IconButton", Color(0, 0, 0, 0), c("ctl"), c("ctl_hover"), c("sub"), c("strong"), 6, 6)
	# tool rail: square toggles, accent when chosen
	_button_variation(t, "ToolButton", Color(0, 0, 0, 0), c("ctl"), c("accent"), c("sub"), c("strong"), 7, 7)
	t.set_stylebox("hover_pressed", "ToolButton", sb(c("accent"), 4, 7, 7))
	t.set_color("icon_pressed_color", "ToolButton", c("on_accent"))
	t.set_color("icon_hover_pressed_color", "ToolButton", c("on_accent"))
	t.set_color("icon_disabled_color", "ToolButton", Color(c("mute"), 0.45))
	t.set_stylebox("disabled", "ToolButton", sb(Color(0, 0, 0, 0), 4, 7, 7))
	# chips: toggles in tool strips (격자, 본, 빛 보기, 어니언 스킨)
	_button_variation(t, "ChipButton", Color(0, 0, 0, 0), c("ctl"), c("ctl"), c("sub"), c("strong"), 8, 4)
	t.set_stylebox("hover_pressed", "ChipButton", sb(c("ctl_hover"), 4, 8, 4))
	t.set_color("icon_pressed_color", "ChipButton", c("accent"))
	t.set_color("icon_hover_pressed_color", "ChipButton", c("accent"))
	t.set_color("font_pressed_color", "ChipButton", c("strong"))
	t.set_constant("h_separation", "ChipButton", 6)

	# segmented control (mode switch, 보간)
	t.set_type_variation("SegTrack", "PanelContainer")
	t.set_stylebox("panel", "SegTrack", sb(c("ctl"), 5, 2, 2))
	t.set_type_variation("SegButton", "Button")
	var seg_on := sb(c("mode_on"), 4, 14, 4)
	if bool(C.get("light", false)):
		seg_on.border_color = c("field_border")
		seg_on.set_border_width_all(1)
	t.set_stylebox("normal", "SegButton", sb(Color(0, 0, 0, 0), 4, 14, 4))
	t.set_stylebox("hover", "SegButton", sb(Color(c("strong"), 0.05), 4, 14, 4))
	t.set_stylebox("pressed", "SegButton", seg_on)
	t.set_stylebox("hover_pressed", "SegButton", seg_on)
	t.set_stylebox("disabled", "SegButton", sb(Color(0, 0, 0, 0), 4, 14, 4))
	t.set_color("font_color", "SegButton", c("sub"))
	t.set_color("font_hover_color", "SegButton", c("text"))
	t.set_color("font_pressed_color", "SegButton", c("strong"))
	t.set_color("font_hover_pressed_color", "SegButton", c("strong"))
	t.set_color("font_disabled_color", "SegButton", c("mute"))
	t.set_font("font", "SegButton", medium)
	# panel tabs (구성 / 그리기 순서)
	_button_variation(t, "TabButton", Color(0, 0, 0, 0), Color(0, 0, 0, 0), c("ctl"), c("sub"), c("text"), 8, 3)
	t.set_stylebox("hover_pressed", "TabButton", sb(c("ctl"), 4, 8, 3))
	t.set_color("font_pressed_color", "TabButton", c("strong"))
	t.set_color("font_hover_pressed_color", "TabButton", c("strong"))

	# check boxes
	t.set_icon("unchecked", "CheckBox", check_box(14, c("field"), c("mute"), false))
	t.set_icon("checked", "CheckBox", check_box(14, c("accent"), Color(0, 0, 0, 0), true))
	t.set_icon("unchecked_disabled", "CheckBox", check_box(14, c("field"), Color(c("mute"), 0.4), false))
	t.set_icon("checked_disabled", "CheckBox", check_box(14, Color(c("mute"), 0.6), Color(0, 0, 0, 0), true))
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(st, "CheckBox", sb(Color(0, 0, 0, 0), 4, 4, 4))
	t.set_stylebox("focus", "CheckBox", StyleBoxEmpty.new())
	t.set_color("font_color", "CheckBox", c("text"))
	t.set_color("font_hover_color", "CheckBox", c("strong"))
	t.set_color("font_pressed_color", "CheckBox", c("text"))
	t.set_color("font_hover_pressed_color", "CheckBox", c("strong"))
	t.set_color("font_disabled_color", "CheckBox", c("mute"))
	t.set_constant("h_separation", "CheckBox", 6)

	# text inputs
	t.set_stylebox("normal", "LineEdit", bordered(c("field"), c("field_border"), 4, 8, 4))
	t.set_stylebox("focus", "LineEdit", bordered(Color(0, 0, 0, 0), c("accent"), 4, 8, 4))
	t.set_stylebox("read_only", "LineEdit", bordered(c("panel"), c("line"), 4, 8, 4))
	t.set_color("font_color", "LineEdit", c("strong"))
	t.set_color("font_placeholder_color", "LineEdit", c("mute"))
	t.set_color("font_uneditable_color", "LineEdit", c("mute"))
	t.set_color("caret_color", "LineEdit", c("accent"))
	t.set_color("selection_color", "LineEdit", Color(c("accent"), 0.35))
	# keyed value: a key-coloured bar on the left
	t.set_type_variation("KeyedField", "LineEdit")
	var keyed := sb(c("field"), 4, 8, 4)
	keyed.border_color = c("key")
	keyed.border_width_left = 3
	t.set_stylebox("normal", "KeyedField", keyed)
	t.set_color("font_color", "KeyedField", c("strong"))
	var updown := icon(14, [{"l": [Vector2(0.3, 0.38), Vector2(0.5, 0.22), Vector2(0.7, 0.38)], "w": 0.1}, {"l": [Vector2(0.3, 0.62), Vector2(0.5, 0.78), Vector2(0.7, 0.62)], "w": 0.1}], c("mute"))
	t.set_icon("updown", "SpinBox", updown)
	var up := icon(14, [{"l": [Vector2(0.3, 0.6), Vector2(0.5, 0.4), Vector2(0.7, 0.6)], "w": 0.1}], c("mute"))
	var down := icon(14, [{"l": [Vector2(0.3, 0.4), Vector2(0.5, 0.6), Vector2(0.7, 0.4)], "w": 0.1}], c("mute"))
	for nm in ["up", "up_hover", "up_pressed", "up_disabled"]:
		t.set_icon(nm, "SpinBox", up)
	for nm in ["down", "down_hover", "down_pressed", "down_disabled"]:
		t.set_icon(nm, "SpinBox", down)
	for nm in ["up_background", "up_background_hovered", "up_background_pressed", "up_background_disabled",
			"down_background", "down_background_hovered", "down_background_pressed", "down_background_disabled"]:
		t.set_stylebox(nm, "SpinBox", StyleBoxEmpty.new())

	# sliders: thin track, accent fill, round grabber
	var slider_track := sb(c("field"), 2, 0, 2)
	slider_track.border_color = c("field_border")
	slider_track.set_border_width_all(1)
	t.set_stylebox("slider", "HSlider", slider_track)
	t.set_stylebox("grabber_area", "HSlider", sb(c("accent"), 2, 0, 2))
	t.set_stylebox("grabber_area_highlight", "HSlider", sb(c("accent_hover"), 2, 0, 2))
	t.set_icon("grabber", "HSlider", icon(14, [{"d": [Vector2(0.5, 0.5), 0.36]}], c("strong")))
	t.set_icon("grabber_highlight", "HSlider", icon(14, [{"d": [Vector2(0.5, 0.5), 0.42]}], c("strong")))
	t.set_icon("grabber_disabled", "HSlider", icon(14, [{"d": [Vector2(0.5, 0.5), 0.36]}], c("mute")))
	t.set_constant("center_grabber", "HSlider", 0)

	# lists
	var sel := sb(c("sel"), 3, 4, 0)
	var hov := sb(Color(c("strong"), 0.04), 3, 4, 0)
	for type in ["Tree", "ItemList"]:
		t.set_stylebox("panel", type, sb(Color(0, 0, 0, 0), 0, 4, 4))
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_stylebox("selected", type, sel)
		t.set_stylebox("selected_focus", type, sel)
		t.set_stylebox("hovered", type, hov)
		t.set_stylebox("hovered_selected", type, sel)
		t.set_stylebox("hovered_selected_focus", type, sel)
		t.set_stylebox("cursor", type, StyleBoxEmpty.new())
		t.set_stylebox("cursor_unfocused", type, StyleBoxEmpty.new())
		t.set_color("font_color", type, c("text"))
		t.set_color("font_hovered_color", type, c("strong"))
		t.set_color("font_selected_color", type, c("sel_text"))
		t.set_color("font_hovered_selected_color", type, c("sel_text"))
		t.set_color("guide_color", type, Color(0, 0, 0, 0))
		t.set_font_size("font_size", type, FS)
	t.set_constant("v_separation", "ItemList", 2)
	t.set_constant("v_separation", "Tree", 0)
	t.set_color("drop_position_color", "Tree", c("accent"))
	t.set_stylebox("button_pressed", "Tree", sb(Color(c("strong"), 0.12), 3, 2, 2))
	t.set_stylebox("button_hover", "Tree", sb(Color(c("strong"), 0.08), 3, 2, 2))
	t.set_constant("button_margin", "Tree", 2)
	t.set_constant("draw_relationship_lines", "Tree", 0)
	t.set_constant("draw_guides", "Tree", 0)
	t.set_constant("item_margin", "Tree", 14)
	t.set_constant("inner_item_margin_top", "Tree", 3)
	t.set_constant("inner_item_margin_bottom", "Tree", 3)
	t.set_constant("inner_item_margin_left", "Tree", 2)
	t.set_constant("h_separation", "Tree", 6)
	t.set_constant("icon_max_width", "Tree", 10)
	t.set_icon("arrow", "Tree", icon(12, [{"l": [Vector2(0.28, 0.4), Vector2(0.5, 0.62), Vector2(0.72, 0.4)], "w": 0.12}], c("mute")))
	t.set_icon("arrow_collapsed", "Tree", icon(12, [{"l": [Vector2(0.4, 0.28), Vector2(0.62, 0.5), Vector2(0.4, 0.72)], "w": 0.12}], c("mute")))
	t.set_icon("arrow_collapsed_mirrored", "Tree", icon(12, [{"l": [Vector2(0.6, 0.28), Vector2(0.38, 0.5), Vector2(0.6, 0.72)], "w": 0.12}], c("mute")))

	# popups, tooltips, dialogs
	var pop := bordered(c("popup"), c("line") if bool(C.get("light", false)) else Color(0, 0, 0, 0.35), 6, 4, 4)
	pop.shadow_color = Color(0, 0, 0, 0.12 if bool(C.get("light", false)) else 0.35)
	pop.shadow_size = 10
	pop.shadow_offset = Vector2(0, 3)
	t.set_stylebox("panel", "PopupMenu", pop)
	t.set_stylebox("hover", "PopupMenu", sb(c("accent"), 3, 8, 4))
	t.set_color("font_color", "PopupMenu", c("text"))
	t.set_color("font_hover_color", "PopupMenu", c("on_accent"))
	t.set_color("font_disabled_color", "PopupMenu", c("mute"))
	t.set_color("font_accelerator_color", "PopupMenu", c("mute"))
	t.set_color("font_separator_color", "PopupMenu", c("mute"))
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_constant("item_start_padding", "PopupMenu", 10)
	t.set_constant("item_end_padding", "PopupMenu", 12)
	var psep := hline()
	t.set_stylebox("separator", "PopupMenu", psep)
	t.set_stylebox("labeled_separator_left", "PopupMenu", psep)
	t.set_stylebox("labeled_separator_right", "PopupMenu", psep)
	t.set_icon("radio_checked", "PopupMenu", icon(14, [{"d": [Vector2(0.5, 0.5), 0.2]}], c("accent")))
	t.set_icon("radio_checked_disabled", "PopupMenu", icon(14, [{"d": [Vector2(0.5, 0.5), 0.2]}], c("mute")))
	t.set_icon("radio_unchecked", "PopupMenu", icon(14, [{"l": circle(Vector2(0.5, 0.5), 0.2), "w": 0.08}], c("mute")))
	t.set_icon("radio_unchecked_disabled", "PopupMenu", empty_icon())
	t.set_icon("submenu", "PopupMenu", icon(14, [{"l": [Vector2(0.4, 0.28), Vector2(0.62, 0.5), Vector2(0.4, 0.72)], "w": 0.1}], c("sub")))
	t.set_stylebox("panel", "TooltipPanel", sb(c("tooltip"), 4, 8, 5))
	t.set_color("font_color", "TooltipLabel", c("tooltip_text"))
	t.set_font_size("font_size", "TooltipLabel", FS)
	# dialogs: square frame; the frame colour shows only in the 32px title strip above the panel
	var win := bordered(c("top"), c("line"), 0, 16, 14)
	win.shadow_color = Color(0, 0, 0, 0.18 if bool(C.get("light", false)) else 0.45)
	win.shadow_size = 20
	win.expand_margin_top = 32
	win.expand_margin_left = 0
	t.set_stylebox("embedded_border", "Window", win)
	t.set_stylebox("embedded_unfocused_border", "Window", win)
	t.set_color("title_color", "Window", c("strong"))
	t.set_font("title_font", "Window", semibold)
	t.set_font_size("title_font_size", "Window", FS)
	t.set_icon("close", "Window", icon(16, [{"l": [Vector2(0.3, 0.3), Vector2(0.7, 0.7)], "w": 0.09}, {"l": [Vector2(0.7, 0.3), Vector2(0.3, 0.7)], "w": 0.09}], c("sub")))
	t.set_icon("close_pressed", "Window", icon(16, [{"l": [Vector2(0.3, 0.3), Vector2(0.7, 0.7)], "w": 0.09}, {"l": [Vector2(0.7, 0.3), Vector2(0.3, 0.7)], "w": 0.09}], c("strong")))
	for dt in ["AcceptDialog", "ConfirmationDialog"]:
		t.set_stylebox("panel", dt, sb(c("panel"), 0, 16, 14))
	t.set_constant("buttons_separation", "AcceptDialog", 8)
	_button_variation(t, "DialogButton", c("ctl"), c("ctl_hover"), c("ctl_press"), c("text"), c("strong"), 14, 5)
	_button_variation(t, "DialogPrimary", c("accent"), c("accent_hover"), c("accent_press"), c("on_accent"), c("on_accent"), 14, 5)
	for n in ["DialogButton", "DialogPrimary"]:
		for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var box: StyleBoxFlat = t.get_stylebox(st, n)
			box.set_corner_radius_all(0)
			box.anti_aliasing = false

	# containers
	_panel(t, "AppBg", sb(c("app"), 0, 0, 0))
	_panel(t, "PanelBox", sb(c("panel"), 0, 0, 0))
	_panel(t, "TopBar", sb(c("top"), 0, 8, 0))
	_panel(t, "StatusBar", sb(c("top"), 0, 12, 0))
	_panel(t, "HeaderBar", strip(c("panel"), c("line"), true, 6, 0))
	_panel(t, "Card", bordered(c("panel"), c("line"), 8, 24, 22))
	_panel(t, "HintCard", sb(c("sel"), 4, 10, 7))
	_panel(t, "Field", bordered(c("field"), c("field_border"), 4, 4, 4))
	_panel(t, "Stage", sb(c("stage"), 0, 0, 0))
	t.set_stylebox("panel", "PanelContainer", StyleBoxEmpty.new())
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	for sc in ["VScrollBar", "HScrollBar"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Color(0, 0, 0, 0)
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
			track.set_content_margin(side, 3)
		t.set_stylebox("scroll", sc, track)
		t.set_stylebox("grabber", sc, sb(Color(c("sub"), 0.35), 3, 0, 0))
		t.set_stylebox("grabber_highlight", sc, sb(Color(c("sub"), 0.55), 3, 0, 0))
		t.set_stylebox("grabber_pressed", sc, sb(Color(c("sub"), 0.7), 3, 0, 0))
	for sp in ["HSplitContainer", "VSplitContainer"]:
		t.set_constant("separation", sp, 1)
		t.set_constant("minimum_grab_thickness", sp, 7)
		t.set_icon("grabber", sp, empty_icon())
		t.set_icon("h_grabber", sp, empty_icon())
		t.set_icon("v_grabber", sp, empty_icon())
	t.set_stylebox("separator", "HSeparator", hline())
	t.set_constant("separation", "HSeparator", 13)
	t.set_stylebox("separator", "VSeparator", vline())
	t.set_constant("separation", "VSeparator", 9)
	return t


static func _label(t: Theme, n: String, f: Font, size: int, col: Color) -> void:
	t.set_type_variation(n, "Label")
	if f != null:
		t.set_font("font", n, f)
	t.set_font_size("font_size", n, size)
	t.set_color("font_color", n, col)


static func _panel(t: Theme, n: String, box: StyleBox) -> void:
	t.set_type_variation(n, "PanelContainer")
	t.set_stylebox("panel", n, box)


static func _button_styles(t: Theme, type: String, normal: Color, hover: Color, pressed: Color, font_col: Color, font_hover: Color, px: float = 10, py: float = 4) -> void:
	t.set_stylebox("normal", type, sb(normal, 4, px, py))
	t.set_stylebox("hover", type, sb(hover, 4, px, py))
	t.set_stylebox("pressed", type, sb(pressed, 4, px, py))
	t.set_stylebox("hover_pressed", type, sb(pressed, 4, px, py))
	t.set_stylebox("disabled", type, sb(Color(normal, normal.a * 0.5), 4, px, py))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	t.set_color("font_color", type, font_col)
	t.set_color("font_hover_color", type, font_hover)
	t.set_color("font_pressed_color", type, font_hover)
	t.set_color("font_hover_pressed_color", type, font_hover)
	t.set_color("font_focus_color", type, font_col)
	t.set_color("font_disabled_color", type, c("mute"))
	t.set_color("icon_normal_color", type, font_col)
	t.set_color("icon_hover_color", type, font_hover)
	t.set_color("icon_pressed_color", type, font_hover)
	t.set_color("icon_hover_pressed_color", type, font_hover)
	t.set_color("icon_focus_color", type, font_col)
	t.set_color("icon_disabled_color", type, Color(c("mute"), 0.6))
	t.set_constant("h_separation", type, 6)


static func _button_variation(t: Theme, n: String, normal: Color, hover: Color, pressed: Color, font_col: Color, font_hover: Color, px: float = 10, py: float = 4) -> void:
	t.set_type_variation(n, "Button")
	_button_styles(t, n, normal, hover, pressed, font_col, font_hover, px, py)
