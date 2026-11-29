## 흔들림 bones: the spring lags behind a moving parent and settles, loops join up, baking writes
## rotation keys and keeps the hand-made ones (rebake starts from them, 되돌리기 restores them),
## settings survive save / open, the playback preview moves the bone.
## <godot> --path app --script res://tests/jiggle_test.gd
extends SceneTree

const Chuckchu = preload("res://core/chuckchu.gd")
const Jiggle = preload("res://editor/jiggle.gd")


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


## root slides left / right, "tail" hangs down from it.
func _rig(stiff: float, damp: float) -> Dictionary:
	var r := Chuckchu.normalize({"fps": 12, "bones": [
		{"name": "root", "length": 8},
		{"name": "tail", "parent": "root", "rot": 90, "length": 20, "jiggle": {"stiff": stiff, "damp": damp, "grav": 0.0}}],
		"animations": {"move": {"length": 1.0, "loop": true, "bones": {
			"root": {"pos": [{"t": 0.0, "v": [0, 0], "i": "ease"}, {"t": 0.5, "v": [30, 0], "i": "ease"}, {"t": 1.0, "v": [0, 0]}]},
			"tail": {"rot": [{"t": 0.0, "v": 90.0, "i": "linear"}, {"t": 1.0, "v": 90.0}]}}}}})
	return r


func _initialize() -> void:
	var fails := 0
	var rig := _rig(0.12, 0.08)
	var anim: Dictionary = rig["animations"]["move"]
	var res := Jiggle.simulate(rig, anim)
	var rots: Array = res["tail"]
	var swing := 0.0
	for v in rots:
		swing = maxf(swing, absf(v - 90.0))
	fails += _check(rots.size() == 13 and swing > 5.0, "a sliding parent makes the tail swing (max %.1f°)" % swing)
	fails += _check(absf(rots[0] - rots[12]) < 1.5, "loop: last frame meets the first (%.2f vs %.2f)" % [rots[0], rots[12]])
	var stiff := Jiggle.simulate(_rig(1.0, 1.0), _rig(1.0, 1.0)["animations"]["move"])
	var max_stiff := 0.0
	for v in stiff["tail"]:
		max_stiff = maxf(max_stiff, absf(v - 90.0))
	fails += _check(max_stiff < 0.5, "stiffness 1, damping 1: follows the animation exactly (%.2f°)" % max_stiff)

	# bake / rebake / unbake
	var hand: Array = anim["bones"]["tail"]["rot"].duplicate(true)
	Jiggle.bake(rig, anim)
	var baked: Array = anim["bones"]["tail"]["rot"]
	fails += _check(baked.size() == 13 and anim["jiggle_src"]["tail"] == hand, "bake: a key per frame, hand-made keys kept")
	var first: Array = baked.map(func(k): return k["v"])
	Jiggle.bake(rig, anim)
	var second: Array = anim["bones"]["tail"]["rot"].map(func(k): return k["v"])
	fails += _check(first == second, "baking again starts from the hand-made keys (same result)")
	var re := Chuckchu.normalize(JSON.parse_string(JSON.stringify(rig)))
	fails += _check(re["bones"][1].has("jiggle") and re["animations"]["move"].has("jiggle_src"), "settings and kept keys survive save / load")
	Jiggle.unbake(anim)
	fails += _check(anim["bones"]["tail"]["rot"] == hand and not anim.has("jiggle_src"), "되돌리기 puts the hand-made keys back")

	# --- app: settings, preview, bake from the menu
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	main._open_example()
	main.select("bone", "arm_l")
	await process_frame
	main.set_bone_jiggle("arm_l", true)
	await process_frame
	var cbs: Array = main.inspector.find_children("*", "CheckBox", true, false).filter(func(c): return c.text == "흔들림 켜기")
	fails += _check(Chuckchu.find_bone(main.rig, "arm_l").has("jiggle") and cbs.size() == 1 and cbs[0].button_pressed, "inspector: 흔들림 켜기 on arm_l")
	main.set_jiggle_value("arm_l", "stiff", 0.08)
	fails += _check(is_equal_approx(Chuckchu.find_bone(main.rig, "arm_l")["jiggle"]["stiff"], 0.08), "탄성 slider value stored")
	main.set_mode("animate")
	main.set_animation("walk")
	main.set_frame(0)
	main.toggle_play()
	var differs := false
	for i in 40:
		main._process(1.0 / 60.0)
		var plain: float = Chuckchu.sample_pose(main.rig, main.current_anim(), main.time)["bones"]["arm_l"]["rot"]
		if absf(main.pose["bones"]["arm_l"]["rot"] - plain) > 0.5:
			differs = true
	main.toggle_play()
	fails += _check(differs, "playing: the preview swings arm_l away from its keys")
	var n_before: int = main.current_anim()["bones"]["arm_l"]["rot"].size()
	main._on_anim_menu(4)
	var n_after: int = main.current_anim()["bones"]["arm_l"]["rot"].size()
	fails += _check(n_after == main.Chuckchu.frame_count(main.rig, main.current_anim()) + 1 and n_after != n_before, "⋯ > 흔들림 키로 굽기 (%d -> %d keys)" % [n_before, n_after])
	main._on_anim_menu(5)
	fails += _check(main.current_anim()["bones"]["arm_l"]["rot"].size() == n_before, "⋯ > 흔들림 굽기 되돌리기")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	main.dirty = false
	quit(fails)
