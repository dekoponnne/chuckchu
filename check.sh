#!/bin/sh
# Parses every script by loading the project headless; prints script errors only.
G="/c/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
cd "${1:-/c/dev/pixelbone/app}" && timeout 120 "$G" --headless --path . --import 2>&1 | grep -A1 -E "SCRIPT ERROR|ERROR:|WARNING" | grep -v "^--$" | head -40
