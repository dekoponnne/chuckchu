#!/bin/sh
# Copies the shared core scripts from the app into the Godot importer addon.
cd "$(dirname "$0")"
cp app/core/chuckchu.gd app/core/chuckchu_builder.gd importers/godot/addons/chuckchu/
echo "addon core synced"
# The AI guide and format spec are built into the exe (척추뼈.exe -- guide / format).
mkdir -p app/docs
cp docs/AI_GUIDE.md docs/FORMAT.md app/docs/
echo "docs copied into the app (embedded on export)"
# The importers are built into the exe too (파일 > Unity / Godot 프로젝트로 내보내기 installs them).
# ".txt" so Godot packs them as plain text instead of compiling them.
mkdir -p app/embed/importers/godot app/embed/importers/unity
for f in importers/godot/addons/chuckchu/*; do
	case "$f" in *.uid) continue;; esac
	cp "$f" "app/embed/importers/godot/$(basename "$f").txt"
done
for f in importers/unity/Chuckchu/Editor/*.cs; do cp "$f" "app/embed/importers/unity/$(basename "$f").txt"; done
echo "importers copied into the app (embedded on export)"
# The guide (도움말 / F1) too: files.txt lists them, each stored as <name>.bin so Godot packs the
# bytes as they are (PNGs would otherwise be imported as textures).
rm -rf app/embed/guide
mkdir -p app/embed/guide/img
cp docs/guide.html app/embed/guide/guide.html.bin
echo "guide.html" > app/embed/guide/files.txt
for f in docs/img/*.png; do
	cp "$f" "app/embed/guide/img/$(basename "$f").bin"
	echo "img/$(basename "$f")" >> app/embed/guide/files.txt
done
echo "guide copied into the app (embedded on export)"
