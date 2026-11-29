## Ground line and optional bone overlay for the command line preview renderer.
extends Node2D

const Ui = preload("res://editor/ui_theme.gd")

var rig: Dictionary
var globals: Dictionary = {}
var area := Rect2()
var show_bones := false


func _draw() -> void:
	draw_line(Vector2(area.position.x, 0), Vector2(area.end.x, 0), Color(0, 0, 0, 0.25), -1.0)
	draw_line(Vector2(0, area.position.y), Vector2(0, area.end.y), Color(0, 0, 0, 0.12), -1.0)
	if not show_bones:
		return
	for b in rig["bones"]:
		if not globals.has(b["name"]):
			continue
		var g: Transform2D = globals[b["name"]]
		draw_line(g.origin, g * Vector2(float(b["length"]), 0.0), Color(Ui.RENDER_BONE, 0.9), -1.0)
		draw_rect(Rect2(g.origin - Vector2(0.5, 0.5), Vector2(1, 1)), Ui.RENDER_JOINT)
