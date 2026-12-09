extends SceneTree

func _initialize() -> void:
	call_deferred("test")

func mouse_button(position: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = position
	event.global_position = position
	event.pressed = pressed
	return event

func test() -> void:
	var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
	root.add_child(graph)
	graph.set_anchors_preset(Control.PRESET_TOP_LEFT)
	graph.size = Vector2(1000, 700)
	var source = graph.add_node(1, "", Vector2(200, 200))
	await process_frame
	var position: Vector2 = source.get_global_transform_with_canvas() * source.get_output_port_position(0)
	graph._input(mouse_button(position, true))
	graph._input(mouse_button(position + Vector2(40, 0), false))
	await process_frame
	assert(graph.get_connection_list().is_empty())
	graph._input(mouse_button(position, true))
	graph._input(mouse_button(position, false))
	await process_frame
	assert(graph.get_connection_list().size() == 1)
	graph._input(mouse_button(position, true))
	graph._input(mouse_button(position, false))
	await process_frame
	assert(graph.get_connection_list().size() == 1)
	print("ARIADNE OUTPUT INPUT TEST PASSED")
	graph.queue_free()
	quit()
