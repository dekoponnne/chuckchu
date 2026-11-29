## Pixel-art normal map and light mask generator.
## Ported from Pixel Art Lighter v3.6.1 (generateTexture), Copyright (c) 2026 Red Hat Sprite, MIT License.
## See THIRD_PARTY_NOTICES.md. Idea: connected same-colour pixel clusters are treated as flat facets and get
## one quantized direction each, so the result stays faceted like the pixel art instead of blobby.
extends RefCounted

const PRESETS := {
	"character": {"strength": 65, "facets": 15, "edge": 2, "floor": 30, "cavity": 20},
	"object": {"strength": 100, "facets": 35, "edge": 3, "floor": 20, "cavity": 35},
	"architecture": {"strength": 100, "facets": 20, "edge": 1, "floor": 30, "cavity": 25},
	"terrain": {"strength": 110, "facets": 50, "edge": 3, "floor": 35, "cavity": 20},
}


static func default_settings(preset: String = "character") -> Dictionary:
	var p: Dictionary = PRESETS[preset]
	return {"source": "auto", "preset": preset, "strength": p["strength"], "normal_strength": 100,
		"edge": p["edge"], "facets": p["facets"], "merge": true,
		"mask": true, "mask_strength": 100, "floor": p["floor"], "ceiling": 255, "cavity": p["cavity"]}


static func _unit(v: Vector3) -> Vector3:
	var l := v.length()
	return v / l if l > 0.0 else Vector3(0, 0, 1)


## Shared analysis: foreground, luminance, same-colour clusters, distance to silhouette edge.
static func _analyze(img: Image) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var n := w * h
	var data := img.get_data()  # RGBA8
	var fg := PackedByteArray()
	fg.resize(n)
	var lum := PackedFloat32Array()
	lum.resize(n)
	var labels := PackedInt32Array()
	labels.resize(n)
	labels.fill(-1)
	var lo := INF
	var hi := -INF
	for i in n:
		var k := i * 4
		fg[i] = 1 if data[k + 3] > 0 else 0
		lum[i] = (0.2126 * data[k] + 0.7152 * data[k + 1] + 0.0722 * data[k + 2]) / 255.0
		if fg[i]:
			lo = minf(lo, lum[i])
			hi = maxf(hi, lum[i])
	var queue := PackedInt32Array()
	queue.resize(n)
	var clusters: Array = []  # {pixels: PackedInt32Array, value}
	for i in n:
		if not fg[i] or labels[i] >= 0:
			continue
		var head := 0
		var tail := 1
		queue[0] = i
		var id := clusters.size()
		var pixels := PackedInt32Array()
		var k := i * 4
		labels[i] = id
		while head < tail:
			var p := queue[head]
			head += 1
			pixels.append(p)
			for q in _adj(p, w, h):
				if fg[q] and labels[q] < 0 and data[q * 4] == data[k] and data[q * 4 + 1] == data[k + 1] and data[q * 4 + 2] == data[k + 2]:
					labels[q] = id
					queue[tail] = q
					tail += 1
		clusters.append({"pixels": pixels, "value": lum[i]})
	var dist := PackedFloat32Array()
	dist.resize(n)
	dist.fill(n)
	var head2 := 0
	var tail2 := 0
	for i in n:
		if not fg[i]:
			continue
		var x := i % w
		var edge := x == 0 or x == w - 1 or i < w or i >= n - w
		if not edge:
			for q in _adj(i, w, h):
				if not fg[q]:
					edge = true
					break
		if edge:
			dist[i] = 1
			queue[tail2] = i
			tail2 += 1
	while head2 < tail2:
		var p := queue[head2]
		head2 += 1
		for q in _adj(p, w, h):
			if fg[q] and dist[q] > dist[p] + 1:
				dist[q] = dist[p] + 1
				queue[tail2] = q
				tail2 += 1
	return {"w": w, "h": h, "n": n, "data": data, "fg": fg, "lum": lum, "labels": labels,
		"clusters": clusters, "dist": dist, "lo": lo, "hi": hi}


static func _adj(i: int, w: int, h: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x := i % w
	var y := i / w
	if x > 0:
		out.append(i - 1)
	if x < w - 1:
		out.append(i + 1)
	if y > 0:
		out.append(i - w)
	if y < h - 1:
		out.append(i + w)
	return out


## Light mask: how much direct light each pixel receives (white = full), from cluster brightness.
static func generate_mask(img: Image, s: Dictionary) -> Image:
	img = _rgba(img)
	var A := _analyze(img)
	var n: int = A["n"]
	var w: int = A["w"]
	var h: int = A["h"]
	var lo: float = A["lo"]
	var rng: float = A["hi"] - lo
	var out := PackedByteArray()
	out.resize(n * 4)
	var strength := float(s.get("mask_strength", 100)) / 100.0
	var floor_v := float(s.get("floor", 20)) / 255.0
	var cavity := float(s.get("cavity", 35)) / 100.0
	var ceiling := float(s.get("ceiling", 255)) / 255.0
	var labels: PackedInt32Array = A["labels"]
	var lum: PackedFloat32Array = A["lum"]
	var fg: PackedByteArray = A["fg"]
	for c in A["clusters"]:
		var value: float = c["value"]
		var t := (value - lo) / rng if rng > 1e-5 else 0.75
		var receive := floor_v + (1.0 - floor_v) * pow(t, 1.15)
		if cavity > 0.0 and t < 0.35:
			var surrounded := 0
			for p in c["pixels"]:
				var higher := 0
				var total := 0
				for q in _adj(p, w, h):
					if fg[q] and labels[q] != labels[p]:
						total += 1
						if lum[q] > value + rng * 0.15:
							higher += 1
				if total > 0 and float(higher) / total > 0.5:
					surrounded += 1
			receive *= 1.0 - cavity * minf(1.0, surrounded / maxf(1.0, sqrt(c["pixels"].size())))
		receive = 1.0 - strength + strength * receive
		var v := int(round(255.0 * clampf(receive, 0.0, ceiling)))
		for p in c["pixels"]:
			out[p * 4] = v
			out[p * 4 + 1] = v
			out[p * 4 + 2] = v
	var data: PackedByteArray = A["data"]
	for i in n:
		out[i * 4 + 3] = data[i * 4 + 3]
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)


## Normal map (RGB = direction, green = up), alpha copied from the sprite.
static func generate_normal(img: Image, s: Dictionary) -> Image:
	img = _rgba(img)
	var A := _analyze(img)
	var n: int = A["n"]
	var w: int = A["w"]
	var h: int = A["h"]
	var fg: PackedByteArray = A["fg"]
	var labels: PackedInt32Array = A["labels"]
	var dist: PackedFloat32Array = A["dist"]
	var lum: PackedFloat32Array = A["lum"]
	var clusters: Array = A["clusters"]
	var lo: float = A["lo"]
	var rng: float = A["hi"] - lo
	var preset := str(s.get("preset", "character"))
	var scale := float(s.get("strength", 100)) / 100.0
	var gain := float(s.get("normal_strength", 100)) / 100.0
	var facets := float(s.get("facets", 35))
	var merge: bool = s.get("merge", true)

	var thin := PackedByteArray()
	thin.resize(n)
	if merge:
		for c in clusters:
			if c["value"] > lo + rng * 0.24:
				continue
			var interior := 0
			for p in c["pixels"]:
				var adj := _adj(p, w, h)
				var all_same := adj.size() == 4
				if all_same:
					for q in adj:
						if labels[q] != labels[p]:
							all_same = false
							break
				if all_same:
					interior += 1
			if float(interior) / c["pixels"].size() < 0.15:
				for p in c["pixels"]:
					thin[p] = 1

	# estimated height field: convex silhouette + brightness
	var field := PackedFloat32Array()
	field.resize(n)
	var convex_k := 0.0 if preset == "architecture" else (0.12 if preset == "terrain" else 0.65)
	var lum_k: float = {"architecture": 3.5, "terrain": 4.0, "character": 1.2}.get(preset, 2.1)
	var dist_cap := 8.0 if preset == "character" else 16.0
	for i in n:
		if fg[i]:
			var normalized := (lum[i] - lo) / rng if rng > 1e-5 else 0.75
			field[i] = sqrt(minf(dist[i], dist_cap)) * convex_k + normalized * lum_k
	for pass_i in int(s.get("edge", 2)):
		var blurred := PackedFloat32Array()
		blurred.resize(n)
		for i in n:
			if fg[i]:
				var sum := field[i] * 2.0
				var count := 2
				for q in _adj(i, w, h):
					if fg[q]:
						sum += field[q]
						count += 1
				blurred[i] = sum / count
		field = blurred

	var dirs: Array = []
	dirs.resize(n)
	for i in n:
		dirs[i] = Vector3(0, 0, 1)
		if fg[i]:
			dirs[i] = _grad_normal(field, fg, i, w, h, scale)

	for c in clusters:
		var sum := Vector3.ZERO
		for p in c["pixels"]:
			var d: Vector3 = dirs[p]
			if preset == "architecture" and Vector2(d.x, d.y).length() < 0.06:
				continue
			sum += d
		if sum.z == 0.0:
			sum = Vector3(0, 0, 1)
		var average := _unit(sum)
		var groups := {}
		var split: bool = facets > 0 and c["pixels"].size() >= int(round(180 - facets * 1.1))
		if split:
			for p in c["pixels"]:
				var d: Vector3 = dirs[p]
				var tilt := Vector2(d.x, d.y).length()
				var key := int(round(atan2(d.y, d.x) / (PI / 2))) if tilt > 0.35 else 9
				if not groups.has(key):
					groups[key] = []
				groups[key].append(p)
		var supported: Array = []
		for g in groups.values():
			if g.size() >= maxf(16, c["pixels"].size() * 0.16):
				supported.append(g)
		var allow := false
		if supported.size() >= 2:
			var means: Array = []
			for g in supported:
				var s3 := Vector3.ZERO
				for p in g:
					s3 += dirs[p]
				means.append(_unit(s3))
			for a in means.size():
				for b in a:
					if (means[a] as Vector3).dot(means[b]) < 0.8 - facets * 0.001:
						allow = true
		var base := _quantize(average, preset, scale)
		for p in c["pixels"]:
			dirs[p] = base
		if allow:
			for g in supported:
				var s3 := Vector3.ZERO
				for p in g:
					s3 += _grad_normal(field, fg, p, w, h, scale)
				var v := _quantize(s3, preset, scale)
				for p in g:
					dirs[p] = v

	if merge:  # outlines take the direction of the surface next to them
		var assigned := PackedByteArray()
		assigned.resize(n)
		var queue := PackedInt32Array()
		queue.resize(n)
		var head := 0
		var tail := 0
		for i in n:
			if fg[i] and not thin[i]:
				assigned[i] = 1
				queue[tail] = i
				tail += 1
		while head < tail:
			var p := queue[head]
			head += 1
			for q in _adj(p, w, h):
				if fg[q] and not assigned[q]:
					assigned[q] = 1
					dirs[q] = dirs[p]
					queue[tail] = q
					tail += 1

	# tiny 1-2 pixel facets take a neighbour's direction
	var seen := PackedByteArray()
	seen.resize(n)
	for i in n:
		if not fg[i] or seen[i]:
			continue
		var group := PackedInt32Array([i])
		seen[i] = 1
		var head := 0
		var di: Vector3 = dirs[i]
		while head < group.size():
			var p := group[head]
			head += 1
			for q in _adj(p, w, h):
				var dq: Vector3 = dirs[q]
				if fg[q] and not seen[q] and absf(dq.x - di.x) < 0.001 and absf(dq.y - di.y) < 0.001:
					seen[q] = 1
					group.append(q)
		if group.size() <= 2:
			var donor := -1
			for p in group:
				for q in _adj(p, w, h):
					if fg[q] and not (q in group):
						donor = q
						break
				if donor >= 0:
					break
			if donor >= 0:
				for r in group:
					dirs[r] = dirs[donor]

	var data: PackedByteArray = A["data"]
	var out := PackedByteArray()
	out.resize(n * 4)
	for i in n:
		var v := Vector3(0, 0, 1)
		if fg[i]:
			var d: Vector3 = dirs[i]
			v = _unit(Vector3(d.x * gain, d.y * gain, d.z))
		out[i * 4] = int(round((v.x + 1.0) * 127.5))
		out[i * 4 + 1] = int(round((v.y + 1.0) * 127.5))
		out[i * 4 + 2] = int(round((v.z + 1.0) * 127.5))
		out[i * 4 + 3] = data[i * 4 + 3]
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)


static func _grad_normal(field: PackedFloat32Array, fg: PackedByteArray, i: int, w: int, h: int, scale: float) -> Vector3:
	var n := w * h
	var x := i % w
	var y := i / w
	var fi := field[i]
	var right := field[i + 1] if x < w - 1 and fg[i + 1] else fi
	var left := field[i - 1] if x > 0 and fg[i - 1] else fi
	var down := field[i + w] if y < h - 1 and i + w < n and fg[i + w] else fi
	var up := field[i - w] if y > 0 and fg[i - w] else fi
	var dx := right - left
	var dy := down - up
	return _unit(Vector3(-dx * scale, dy * scale, 1.0))


static func _quantize(v: Vector3, preset: String, scale: float) -> Vector3:
	v = _unit(v)
	var tilt := Vector2(v.x, v.y).length()
	if tilt < 0.12:
		return Vector3(0, 0, 1)
	var angle: float = roundf(atan2(v.y, v.x) / (PI / 4)) * PI / 4
	var elevation := 0.9
	if preset == "architecture":
		elevation = minf(0.9, 0.6 * scale)
	elif tilt < 0.3:
		elevation = 0.24
	elif tilt < 0.6:
		elevation = 0.48
	elif tilt < 0.85:
		elevation = 0.72
	return Vector3(cos(angle) * elevation, sin(angle) * elevation, sqrt(1.0 - elevation * elevation))


static func _rgba(img: Image) -> Image:
	if img.get_format() != Image.FORMAT_RGBA8:
		img = img.duplicate()
		img.convert(Image.FORMAT_RGBA8)
	return img


## Flat normal map (everything faces the viewer) of the same size, used when a part has normals off.
static func flat_normal(img: Image) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	out.fill(Color8(128, 128, 255, 255))
	return out
