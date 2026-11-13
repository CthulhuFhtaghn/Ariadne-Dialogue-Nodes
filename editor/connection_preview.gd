@tool
extends Control

var outline_rect := Rect2():
	set(value):
		if outline_rect != value:
			outline_rect = value
			queue_redraw()

var connection_points := PackedVector2Array():
	set(value):
		connection_points = value
		queue_redraw()

func _draw() -> void:
	var preview_color := Color(0.65, 0.78, 1.0, 0.9)
	if connection_points.size() >= 2:
		draw_polyline(connection_points, preview_color, 2.0, true)
	if outline_rect.has_area():
		draw_rect(outline_rect, preview_color, false, 2.0, true)
