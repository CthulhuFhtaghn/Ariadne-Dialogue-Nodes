@tool
extends Control

var outline_rect := Rect2():
	set(value):
		if outline_rect != value:
			outline_rect = value
			queue_redraw()

func _draw() -> void:
	if outline_rect.has_area():
		draw_rect(outline_rect, Color(0.65, 0.78, 1.0, 0.9), false, 2.0, true)
