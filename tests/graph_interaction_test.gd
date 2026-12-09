@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred("_run_interaction_test")

func _run_interaction_test() -> void:
	await _test_connected_node_obstacles()
	for id in [0, 1, 3, 4, 5, 6, 7, 9]:
		var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
		get_tree().root.add_child(graph)
		graph.set_anchors_preset(Control.PRESET_TOP_LEFT)
		graph.size = Vector2(2000, 1000)
		graph.undo_redo = get_undo_redo()
		var source = graph.add_node(id, "", Vector2(100, 100))
		if id == 1:
			source.size.y += 100.0
		for i in 8:
			await get_tree().process_frame
			graph._refresh_output_icons()
		assert(source.get_slot_custom_icon_right(source.get_output_port_slot(0)) == graph.ADD_PORT_ICON)
		var port: Vector2 = source.get_global_transform_with_canvas() * source.get_output_port_position(0)
		graph._update_connection_preview(port)
		for i in 6: await get_tree().process_frame
		var predicted: Rect2 = graph.connection_preview.outline_rect
		var predicted_line: PackedVector2Array = graph.connection_preview.connection_points.duplicate()
		assert(predicted.has_area() and predicted_line.size() >= 2)
		graph._update_connection_preview(port + Vector2(40, 40))
		assert(not graph.connection_preview.outline_rect.has_area())
		assert(graph.connection_preview.connection_points.is_empty())
		graph._create_connected_copy(source.name, 0)
		for i in 9:
			await get_tree().process_frame
			graph._refresh_output_icons()
		assert(not graph.connection_preview.outline_rect.has_area())
		assert(graph.connection_preview.connection_points.is_empty())
		var connection: Dictionary = graph.get_connection_list()[0]
		var target = graph.get_node(NodePath(connection.to_node))
		assert(int(String(target.name).split('_')[0]) == graph.DIALOGUE_NODE_TYPE)
		assert(source.get_slot_custom_icon_right(source.get_output_port_slot(0)) == null)
		assert(absf((source.position_offset.y + source.size.y / 2.0) - (target.position_offset.y + target.size.y / 2.0)) < 1.0)
		var transform: Transform2D = graph.connection_preview.get_global_transform_with_canvas().affine_inverse()
		var actual_pos: Vector2 = transform * (target.get_global_transform_with_canvas() * Vector2.ZERO)
		var actual_end: Vector2 = transform * (target.get_global_transform_with_canvas() * target.size)
		assert(predicted.position.distance_to(actual_pos) < 2.0)
		assert(predicted.size.distance_to(actual_end - actual_pos) < 2.0)
		var source_port: Vector2 = transform * (source.get_global_transform_with_canvas() * source.get_output_port_position(0))
		var target_port: Vector2 = transform * (target.get_global_transform_with_canvas() * target.get_input_port_position(0))
		assert(predicted_line[0].distance_to(source_port) < 2.0)
		assert(predicted_line[-1].distance_to(target_port) < 2.0)
		graph.queue_free()
		await get_tree().process_frame
	for scale_value in [0.5, 1.5, 2.0]:
		var scaled = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
		get_tree().root.add_child(scaled)
		scaled.set_anchors_preset(Control.PRESET_TOP_LEFT)
		scaled.size = Vector2(2000, 1000)
		scaled.zoom = scale_value
		var scaled_source = scaled.add_node(1, "", Vector2(100, 100))
		for i in 3: await get_tree().process_frame
		scaled.scroll_offset = Vector2.ZERO
		await get_tree().process_frame
		var scaled_port: Vector2 = scaled_source.get_global_transform_with_canvas() * scaled_source.get_output_port_position(0)
		scaled._update_connection_preview(scaled_port)
		for i in 6: await get_tree().process_frame
		var outline: Rect2 = scaled.connection_preview.outline_rect
		var preview_line: PackedVector2Array = scaled.connection_preview.connection_points.duplicate()
		assert(outline.has_area() and preview_line.size() >= 2)
		scaled._create_connected_copy(scaled_source.name, 0)
		for i in 3: await get_tree().process_frame
		var scaled_target = scaled.get_node(NodePath(scaled.get_connection_list()[0].to_node))
		var to_overlay: Transform2D = scaled.connection_preview.get_global_transform_with_canvas().affine_inverse()
		var pos: Vector2 = to_overlay * (scaled_target.get_global_transform_with_canvas() * Vector2.ZERO)
		var end: Vector2 = to_overlay * (scaled_target.get_global_transform_with_canvas() * scaled_target.size)
		assert(outline.position.distance_to(pos) < 2.0 and outline.size.distance_to(end - pos) < 2.0)
		var actual_input: Vector2 = to_overlay * (scaled_target.get_global_transform_with_canvas() * scaled_target.get_input_port_position(0))
		assert(preview_line[-1].distance_to(actual_input) < 2.0)
		scaled.queue_free()
		await get_tree().process_frame
	var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
	get_tree().root.add_child(graph)
	graph.set_anchors_preset(Control.PRESET_TOP_LEFT)
	graph.size = Vector2(1400, 700)
	graph.undo_redo = get_undo_redo()
	var source = graph.add_node(1, "", Vector2(100, 100))
	for i in 3: await get_tree().process_frame
	graph._create_connected_copy(source.name, 0)
	for i in 3: await get_tree().process_frame
	var target = graph.get_node(NodePath(graph.get_connection_list()[0].to_node))
	var start: Vector2 = graph.get_global_transform_with_canvas().affine_inverse() * (source.get_global_transform_with_canvas() * source.get_output_port_position(0))
	var end: Vector2 = graph.get_global_transform_with_canvas().affine_inverse() * (target.get_global_transform_with_canvas() * target.get_input_port_position(0))
	var line: PackedVector2Array = graph.get_connection_line(start, end)
	var middle: Vector2 = graph.get_global_transform_with_canvas() * ((line[0] + line[-1]) / 2.0)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = middle
	graph._input(click)
	assert(graph.get_connection_list().is_empty())
	var history: UndoRedo = get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(graph))
	assert(history.undo())
	assert(graph.get_connection_list().size() == 1)
	assert(history.redo())
	assert(graph.get_connection_list().is_empty())
	graph.queue_free()
	print("ARIADNE GRAPH INTERACTION TEST PASSED")


func _test_connected_node_obstacles() -> void:
	for port_index in [0, 1]:
		var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
		get_tree().root.add_child(graph)
		graph.size = Vector2(2000, 1200)
		var source = graph.add_node(5, "", Vector2(100, 400))
		for i in 8:
			await get_tree().process_frame
			graph._refresh_output_icons()
		var initial: Vector2 = source.position_offset + Vector2(source.size.x + 100.0, (source.size.y - 240.0) / 2.0)
		var obstacle = graph.add_node(1, "", initial)
		for i in 4: await get_tree().process_frame
		var port_position: Vector2 = source.get_global_transform_with_canvas() * source.get_output_port_position(port_index)
		graph._update_connection_preview(port_position)
		for i in 6: await get_tree().process_frame
		var preview: Rect2 = graph.connection_preview.outline_rect
		graph._create_connected_copy(source.name, port_index)
		for i in 9: await get_tree().process_frame
		var target = graph.get_node(NodePath(graph.get_connection_list()[0].to_node))
		assert(not Rect2(target.position_offset, target.size).intersects(Rect2(obstacle.position_offset, obstacle.size)))
		assert(target.position_offset.y < obstacle.position_offset.y if port_index == 0 else target.position_offset.y > obstacle.position_offset.y)
		var to_overlay: Transform2D = graph.connection_preview.get_global_transform_with_canvas().affine_inverse()
		assert(preview.position.distance_to(to_overlay * (target.get_global_transform_with_canvas() * Vector2.ZERO)) < 2.0)
		graph.queue_free()
		await get_tree().process_frame
	var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
	get_tree().root.add_child(graph)
	var source = graph.add_node(5, "", Vector2(100, 400))
	for i in 8:
		await get_tree().process_frame
		graph._refresh_output_icons()
	var target_size := Vector2(300, 240)
	var initial: Vector2 = source.position_offset + Vector2(source.size.x + 100.0, (source.size.y - target_size.y) / 2.0)
	graph.add_node(1, "", initial)
	graph.add_node(1, "", initial + Vector2(0, -260))
	for i in 4: await get_tree().process_frame
	assert(graph._connected_node_position(source, 0, target_size).y > initial.y)
	graph.add_node(1, "", initial + Vector2(0, 260))
	for i in 4: await get_tree().process_frame
	var current_initial: Vector2 = source.position_offset + Vector2(source.size.x + 100.0, (source.size.y - target_size.y) / 2.0)
	assert(graph._connected_node_position(source, 0, target_size) == current_initial)
	graph.queue_free()
