## 도움말 / F1: the built-in guide is written to user://guide (guide.html + img/) unchanged, ready
## for the browser. (Under --script the browser itself is not opened.)
## <godot> --path app --script res://tests/guide_test.gd
extends SceneTree


func _check(cond: bool, what: String) -> int:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	return 0 if cond else 1


func _initialize() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	var fails := 0
	var page: String = main.open_guide()
	var docs := ProjectSettings.globalize_path("res://").path_join("../docs")
	fails += _check(page != "" and FileAccess.get_file_as_bytes(page) == FileAccess.get_file_as_bytes(docs.path_join("guide.html")), "guide.html written unchanged")
	var html := FileAccess.get_file_as_string(page)
	var re := RegEx.create_from_string('src="(img/[^"]+)"')
	var missing: Array = []
	for m in re.search_all(html):
		var rel := m.get_string(1)
		if FileAccess.get_file_as_bytes(page.get_base_dir().path_join(rel)) != FileAccess.get_file_as_bytes(docs.path_join(rel)):
			missing.append(rel)
	fails += _check(missing.is_empty(), "every image the guide uses is there %s" % str(missing))
	var menu_ok := false
	for mb in main.find_children("*", "MenuButton", true, false):
		if mb.text == "도움말":
			menu_ok = mb.get_popup().get_item_text(0).contains("설명서") and mb.get_popup().item_count == 1
	fails += _check(menu_ok, "도움말 menu has the guide item only")
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	quit(fails)
