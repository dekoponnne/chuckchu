## Headless tests: godot --headless --path app --script res://tests/run_tests.gd
## Also writes samples/hero/expected.json used to compare the Unity / Godot importers.
extends SceneTree

const Chuckchu = preload("res://core/chuckchu.gd")
const Builder = preload("res://core/chuckchu_builder.gd")
const RigEdit = preload("res://editor/rig_edit.gd")
const MeshTools = preload("res://editor/mesh_tools.gd")

var failures := 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		failures += 1
		print("  FAIL ", what)


func near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps


func _init() -> void:
	var dir := ProjectSettings.globalize_path("res://").path_join("../samples/hero").simplify_path()
	var path := dir.path_join("hero.chuckchu")
	var rig := Chuckchu.load_file(path)
	check(not rig.is_empty(), "load sample")

	print("format")
	var j1 := Chuckchu.to_json(rig)
	var j2 := Chuckchu.to_json(Chuckchu.parse(j1))
	check(j1 == j2, "json round trip is stable")
	check(rig["bones"][0]["name"] == "root", "bones ordered parents first")

	print("sampling")
	var ease_v: float = Chuckchu.sample_keys([{"t": 0.0, "v": 0.0, "i": "ease"}, {"t": 1.0, "v": 10.0, "i": "linear"}], 0.25, 0.0)
	check(near(ease_v, 1.25), "ease in-out quad at 0.25 = 1.25 (got %s)" % ease_v)
	var step_v: float = Chuckchu.sample_keys([{"t": 0.0, "v": 1.0, "i": "step"}, {"t": 1.0, "v": 5.0, "i": "linear"}], 0.99, 0.0)
	check(near(step_v, 1.0), "step holds value")
	var idle: Dictionary = rig["animations"]["idle"]
	var p := Chuckchu.sample_pose(rig, idle, 0.25)
	check(near(p["bones"]["chest"]["rot"], 1.5), "idle chest rot @0.25 = 1.5 (got %s)" % p["bones"]["chest"]["rot"])
	check(p["slots"]["head"]["attachment"] == "head", "head visible @0.25")
	p = Chuckchu.sample_pose(rig, idle, 0.8)
	check(p["slots"]["head"]["attachment"] == "head_blink", "blink @0.8")
	var walk: Dictionary = rig["animations"]["walk"]
	p = Chuckchu.sample_pose(rig, walk, 0.1)
	check(near(p["bones"]["leg_l"]["rot"], 192.5), "walk stepped leg_l @0.1 -> frame 1 = 192.5 (got %s)" % p["bones"]["leg_l"]["rot"])
	p = Chuckchu.sample_pose(rig, walk, 0.5)
	check(p["slots"]["arm_r"]["order"] == 9, "draw order key @0.5")
	p = Chuckchu.sample_pose(rig, {}, 0.0)
	check(near(p["bones"]["hip"]["y"], -20.0), "setup pose")
	check(Chuckchu.frame_count(rig, walk) == 8, "walk has 8 frames")

	print("mesh")
	var cape: Dictionary = Chuckchu.find_slot(rig, "cape")["attachments"]["cape"]
	check(cape["type"] == "mesh", "cape is a mesh")
	var ok_w := true
	for wl in cape["weights"]:
		var tot := 0.0
		for pr in wl:
			tot += pr[1]
		if wl.size() > 4 or not near(tot, 1.0, 0.0001):
			ok_w = false
	check(ok_w and cape["weights"].size() == int(cape["verts"].size() / 2.0), "weights: one list per vertex, <=4 bones, sum 1")
	var rest := Chuckchu.compute_globals(rig)
	var same := Chuckchu.skin_mesh(cape, "cape", rest, rest)
	check(same[0].distance_to(Vector2(cape["verts"][0], cape["verts"][1])) < 0.001, "skinning at setup pose = rest verts")

	print("ik")
	var pb: Dictionary = Chuckchu.setup_pose(rig)["bones"]
	var target := Vector2(-8, -24)
	var res := RigEdit.solve_ik(rig, pb, "shin_l", target)
	for bn in res:
		pb[bn]["rot"] = res[bn]
	var g := Chuckchu.compute_globals(rig, pb)
	var tip: Vector2 = (g["shin_l"] as Transform2D) * Vector2(10, 0)
	check(tip.distance_to(target) < 0.05, "two-bone IK reaches target (dist %s)" % tip.distance_to(target))

	print("builder")
	var b = Builder.new()
	var root: Node2D = b.build(rig, func(_n): return null)
	check(b.bone_nodes.size() == rig["bones"].size(), "one Bone2D per bone")
	var poly: Polygon2D = b.att_nodes["cape"]["cape"]
	check(poly.get_bone_count() >= 2, "cape Polygon2D has bone weights (%d bones)" % poly.get_bone_count())
	check(b.node_paths["bone:shin_l"] == "Skeleton/root/hip/leg_l/shin_l", "bone node path")
	b.apply_pose(Chuckchu.sample_pose(rig, walk, 0.5))
	check(b.att_nodes["arm_r"]["arm_r"].z_index == 9, "apply_pose sets z order")
	root.free()

	print("edit ops")
	var r2: Dictionary = rig.duplicate(true)
	var nn := RigEdit.rename_bone(r2, "cape", "cloak")
	check(nn == "cloak" and r2["animations"]["walk"]["bones"].has("cloak") and Chuckchu.find_slot(r2, "cape")["bone"] == "cloak", "rename bone updates references")
	var g_before := Chuckchu.compute_globals(r2)
	RigEdit.reparent_bone(r2, "arm_l", "root")
	var g_after := Chuckchu.compute_globals(r2)
	check(g_before["arm_l"].origin.distance_to(g_after["arm_l"].origin) < 0.001, "reparent keeps position")
	RigEdit.delete_bone(r2, "cape2")
	var still_ok := true
	for wl in Chuckchu.find_slot(r2, "cape")["attachments"]["cape"]["weights"]:
		for pr in wl:
			if pr[0] == "cape2":
				still_ok = false
	check(still_ok, "delete bone removes its weights")

	# expected values for importer checks
	var exp: Array = []
	for an in ["idle", "walk"]:
		for t in [0.0, 0.25, 0.4, 0.5]:
			var pose := Chuckchu.sample_pose(rig, rig["animations"][an], t)
			for bn in ["hip", "chest", "leg_l", "shin_l", "cape2"]:
				var v: Dictionary = pose["bones"][bn]
				exp.append({"anim": an, "t": t, "bone": bn, "rot": v["rot"], "x": v["x"], "y": v["y"]})
			exp.append({"anim": an, "t": t, "slot": "head", "attachment": pose["slots"]["head"]["attachment"],
				"order_arm_r": pose["slots"]["arm_r"]["order"]})
	var f := FileAccess.open(dir.path_join("expected.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(exp, "\t", false))
	f.close()

	print("embedded docs")
	var docs_dir := ProjectSettings.globalize_path("res://").path_join("../docs")
	for n in ["AI_GUIDE.md", "FORMAT.md"]:
		var inside := FileAccess.get_file_as_string("res://docs/" + n)
		var outside := FileAccess.get_file_as_string(docs_dir.path_join(n))
		check(inside != "" and inside == outside, "app/docs/%s matches docs/%s (run ./sync_addon.sh)" % [n, n])
	var EngineExport = load("res://editor/engine_export.gd")
	var src_of := {"godot": "../importers/godot/addons/chuckchu/", "unity": "../importers/unity/Chuckchu/Editor/"}
	for engine in EngineExport.FILES:
		for ef in EngineExport.FILES[engine]:
			var inside: String = FileAccess.get_file_as_string(EngineExport.EMBED + ef[0])
			var outside: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join(src_of[engine] + ef[1].get_file()))
			check(inside != "" and inside == outside, "embedded importer %s is up to date (run ./sync_addon.sh)" % ef[1].get_file())
	var guide_in := FileAccess.get_file_as_bytes("res://embed/guide/guide.html.bin")
	var guide_out := FileAccess.get_file_as_bytes(docs_dir.path_join("guide.html"))
	check(guide_in.size() > 0 and guide_in == guide_out, "embedded guide.html is up to date (run ./sync_addon.sh)")
	var listed := FileAccess.get_file_as_string("res://embed/guide/files.txt").split("\n", false).size()
	check(listed == 1 + Array(DirAccess.get_files_at(docs_dir.path_join("img"))).filter(func(n): return n.ends_with(".png")).size(), "every guide image is embedded")

	print("\n%s (%d failures)" % ["ALL PASSED" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)
