## Export a character straight into a Unity or Godot project: finds the project root from any
## folder inside it, installs / updates the importer (built into the exe under res://embed), and
## writes the character to a fixed spot. The importer files are copied in by ./sync_addon.sh.
extends RefCounted

const EMBED := "res://embed/importers/"
const GODOT_PLUGIN := "res://addons/chuckchu/plugin.cfg"

## engine -> [[embedded file, destination relative to the project root], ...]
const FILES := {
	"godot": [
		["godot/plugin.cfg.txt", "addons/chuckchu/plugin.cfg"],
		["godot/plugin.gd.txt", "addons/chuckchu/plugin.gd"],
		["godot/chuckchu.gd.txt", "addons/chuckchu/chuckchu.gd"],
		["godot/chuckchu_builder.gd.txt", "addons/chuckchu/chuckchu_builder.gd"],
		["godot/chuckchu_import.gd.txt", "addons/chuckchu/chuckchu_import.gd"],
	],
	"unity": [
		["unity/ChuckchuImporter.cs.txt", "Assets/Chuckchu/Editor/ChuckchuImporter.cs"],
		["unity/ChuckchuJson.cs.txt", "Assets/Chuckchu/Editor/ChuckchuJson.cs"],
	],
}

## Where characters go, relative to the project root.
const CHAR_DIR := {"unity": "Assets/Characters", "godot": "characters"}
const NAMES := {"unity": "Unity", "godot": "Godot"}


static func is_root(engine: String, dir: String) -> bool:
	if engine == "godot":
		return FileAccess.file_exists(dir.path_join("project.godot"))
	return DirAccess.dir_exists_absolute(dir.path_join("Assets")) and DirAccess.dir_exists_absolute(dir.path_join("ProjectSettings"))


## The project root at `dir` or above it (so any folder inside the project works), or "".
static func find_root(engine: String, dir: String) -> String:
	var d := dir.simplify_path().replace("\\", "/")
	for i in 32:
		if d == "" or not DirAccess.dir_exists_absolute(d):
			return ""
		if is_root(engine, d):
			return d
		var up := d.get_base_dir()
		if up == d:
			return ""
		d = up
	return ""


## Copies the importer into the project (overwrites an older one). Returns "" or an error.
static func install_importer(engine: String, root: String) -> String:
	_move_old_importer(engine, root)
	for f in FILES[engine]:
		var text := FileAccess.get_file_as_string(EMBED + f[0])
		if text == "":
			return "이 빌드에 임포터 파일이 없습니다: " + f[0]
		var dest: String = root.path_join(f[1])
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		var out := FileAccess.open(dest, FileAccess.WRITE)
		if out == null:
			return "임포터를 쓰지 못했습니다: " + dest
		out.store_string(text)
		out.close()
	if engine == "godot":
		return enable_godot_plugin(root.path_join("project.godot"))
	return ""


## Before the rename the importer lived in addons/pixelbone (Godot) / Assets/PixelBone (Unity).
## The folder is moved (with Godot .uid / Unity .meta files, so references stay valid) instead of
## leaving two importers for the same file type; the old plugin entry in project.godot is renamed.
const OLD_DIRS := {"godot": ["addons/pixelbone", "addons/chuckchu"], "unity": ["Assets/PixelBone", "Assets/Chuckchu"]}
## [old file name, new file name] inside that folder (Unity: inside Editor/).
const OLD_FILES := {
	"godot": [["pxb.gd", "chuckchu.gd"], ["pxb_builder.gd", "chuckchu_builder.gd"], ["pxb_import.gd", "chuckchu_import.gd"]],
	"unity": [["PxbImporter.cs", "ChuckchuImporter.cs"], ["PxbJson.cs", "ChuckchuJson.cs"]],
}


static func _move_old_importer(engine: String, root: String) -> void:
	var old: String = root.path_join(OLD_DIRS[engine][0])
	var new: String = root.path_join(OLD_DIRS[engine][1])
	if DirAccess.dir_exists_absolute(old):
		if DirAccess.dir_exists_absolute(new):
			_remove_tree(old)
		else:
			DirAccess.rename_absolute(old, new)
		if engine == "unity" and FileAccess.file_exists(old + ".meta"):
			if FileAccess.file_exists(new + ".meta"):
				DirAccess.remove_absolute(old + ".meta")
			else:
				DirAccess.rename_absolute(old + ".meta", new + ".meta")
	# old file names inside the folder (pxb*.gd / Pxb*.cs): drop the script, keep its .uid / .meta
	# under the new name so Godot uids and Unity GUIDs stay the same
	var sub := "" if engine == "godot" else "Editor"
	var side := ".uid" if engine == "godot" else ".meta"
	for pair in OLD_FILES[engine]:
		var o: String = new.path_join(sub).path_join(pair[0])
		var n: String = new.path_join(sub).path_join(pair[1])
		if FileAccess.file_exists(o):
			DirAccess.remove_absolute(o)
		if FileAccess.file_exists(o + side):
			if FileAccess.file_exists(n + side):
				DirAccess.remove_absolute(o + side)
			else:
				DirAccess.rename_absolute(o + side, n + side)
	if engine == "godot":
		var pf := root.path_join("project.godot")
		var text := FileAccess.get_file_as_string(pf)
		var old_cfg := '"res://addons/pixelbone/plugin.cfg"'
		if text.contains(old_cfg):
			text = text.replace(", " + old_cfg, "").replace(old_cfg + ", ", "") if text.contains('"' + GODOT_PLUGIN + '"') else text.replace(old_cfg, '"' + GODOT_PLUGIN + '"')
			var f := FileAccess.open(pf, FileAccess.WRITE)
			if f != null:
				f.store_string(text)
				f.close()


static func _remove_tree(dir: String) -> void:
	for d in DirAccess.get_directories_at(dir):
		_remove_tree(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


## Turns the addon on in project.godot ([editor_plugins] enabled=...). Leaves other plugins alone.
static func enable_godot_plugin(project_file: String) -> String:
	var text := FileAccess.get_file_as_string(project_file)
	if text == "" and not FileAccess.file_exists(project_file):
		return "project.godot을 찾지 못했습니다."
	if text.contains('"' + GODOT_PLUGIN + '"'):
		return ""
	var re := RegEx.create_from_string("(?m)^enabled=PackedStringArray\\((.*)\\)\\s*$")
	var sec := text.find("[editor_plugins]")
	if sec >= 0:
		var m := re.search(text, sec)
		if m != null:
			var inner := m.get_string(1).strip_edges()
			var items := ('"%s"' % GODOT_PLUGIN) if inner == "" else inner + ', "%s"' % GODOT_PLUGIN
			text = text.substr(0, m.get_start()) + "enabled=PackedStringArray(%s)" % items + text.substr(m.get_end())
		else:
			var eol := text.find("\n", sec)
			eol = text.length() if eol < 0 else eol
			text = text.substr(0, eol) + '\n\nenabled=PackedStringArray("%s")' % GODOT_PLUGIN + text.substr(eol)
	else:
		if not text.ends_with("\n"):
			text += "\n"
		text += '\n[editor_plugins]\n\nenabled=PackedStringArray("%s")\n' % GODOT_PLUGIN
	var f := FileAccess.open(project_file, FileAccess.WRITE)
	if f == null:
		return "project.godot을 고치지 못했습니다 (Godot 에디터가 열려 있으면 닫고 다시 해 보세요)."
	f.store_string(text)
	f.close()
	return ""


## Folder the character goes to inside the project.
static func character_dir(engine: String, root: String, char_name: String) -> String:
	return root.path_join(CHAR_DIR[engine]).path_join(char_name)
