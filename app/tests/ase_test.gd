## Compares the Aseprite reader against per-layer PNGs exported by Aseprite itself.
## godot --headless --path app --script res://tests/ase_test.gd -- <dir with rgba/indexed/gray.aseprite and ref_* folders>
extends SceneTree

const Ase = preload("res://editor/aseprite.gd")


func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var fails := 0
	for kind in ["rgba", "indexed", "gray"]:
		var doc := Ase.read(dir.path_join(kind + ".aseprite"))
		if doc["error"] != "":
			print("FAIL %s: %s" % [kind, doc["error"]])
			fails += 1
			continue
		var names := PackedStringArray()
		for l in doc["layers"]:
			names.append("%s(t%d L%d %s%s)" % [l["name"], l["type"], l["level"], "v" if l["visible"] else "hidden",
				" bg" if l["flags"] & Ase.LAYER_BACKGROUND else ""])
		print("%s: %dx%d depth %d, frames %d, tags %s\n  layers bottom->top: %s" % [kind, doc["width"], doc["height"],
			doc["depth"], doc["frames"].size(), doc["tags"], ", ".join(names)])
		for l in doc["layers"]:
			if l["type"] != Ase.TYPE_NORMAL:
				continue
			for fr in doc["frames"].size():
				var ref_path := dir.path_join("ref_%s/%s_%d.png" % [kind, l["name"], fr])
				var mine := Ase.layer_image(doc, l["index"], fr)
				if not FileAccess.file_exists(ref_path):
					var used := mine.get_used_rect()
					print("  -    %s f%d: no reference png (ours used rect %s)" % [l["name"], fr, used])
					continue
				var ref := Image.load_from_file(ref_path)
				ref.convert(Image.FORMAT_RGBA8)
				if kind == "indexed" and int(l["opacity"]) < 255:
					# Aseprite's indexed PNG export drops layer opacity; apply it to the reference
					for y in ref.get_height():
						for x in ref.get_width():
							var c := ref.get_pixel(x, y)
							c.a = round(c.a * 255.0 * int(l["opacity"]) / 255.0) / 255.0
							ref.set_pixel(x, y, c)
				var bad := 0
				var first_bad := ""
				for y in doc["height"]:
					for x in doc["width"]:
						var a := mine.get_pixel(x, y)
						var b := ref.get_pixel(x, y)
						var diff: float = maxf(absf(a.a - b.a), 0.0)
						if b.a > 0.01 or a.a > 0.01:
							diff = maxf(diff, maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))))
						if diff > 2.5 / 255.0:
							bad += 1
							if first_bad == "":
								first_bad = "(%d,%d) ours %s ref %s" % [x, y, a, b]
				if bad == 0:
					print("  ok   %s f%d matches" % [l["name"], fr])
				else:
					fails += 1
					print("  FAIL %s f%d: %d pixels differ, first %s" % [l["name"], fr, bad, first_bad])
	print("ALL PASSED" if fails == 0 else "FAILED (%d)" % fails)
	quit(1 if fails > 0 else 0)
