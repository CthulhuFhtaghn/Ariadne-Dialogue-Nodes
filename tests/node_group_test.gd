@tool
extends EditorPlugin


func _enter_tree() -> void:
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().create_timer(15.0).timeout.connect(func(): get_tree().quit(1))
	call_deferred('_run')


func _graph() -> GraphEdit:
	var graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	get_editor_interface().get_editor_main_screen().add_child(graph)
	graph.set_anchors_preset(Control.PRESET_TOP_LEFT)
	graph.size = Vector2(1800, 1000)
	graph.undo_redo = get_undo_redo()
	return graph


func _history(graph: GraphEdit) -> UndoRedo:
	return get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(graph))


func _settle(frames := 10) -> void:
	for i in frames:
		await get_tree().process_frame


func _contains(group: GraphFrame, node: GraphElement) -> bool:
	return Rect2(group.position_offset, group.size).encloses(Rect2(node.position_offset, node.size))


func _run() -> void:
	var graph = _graph()
	var group: GraphFrame = graph.add_node(8, '', Vector2(60, 60))
	assert(group.title == 'NodeGroup')
	var source = graph.add_node(1, '', Vector2(100, 120))
	graph.attach_node_to_group(source.name, group.name)
	await _settle()
	var before := Rect2(group.position_offset, group.size)

	# "+" on an output of a grouped node: the new node joins the same NodeGroup.
	graph._create_connected_copy(source.name, 0)
	await _settle()
	var connection: Dictionary = graph.get_connection_list()[0]
	var created: GraphElement = graph.get_node(NodePath(connection.to_node))
	assert(group.attached_nodes.has(created.name))
	assert(graph.get_element_frame(created.name) == group)
	assert(created.get_titlebar_hbox().has_node('DetachButton'))
	var after := Rect2(group.position_offset, group.size)
	assert(after.size.x > before.size.x)
	assert(_contains(group, source) and _contains(group, created))

	# Undo removes the node and restores the NodeGroup; redo brings both back.
	assert(_history(graph).undo())
	await _settle()
	assert(not group.attached_nodes.has(created.name))
	assert(created.get_parent() == null)
	assert(Rect2(group.position_offset, group.size).is_equal_approx(before))
	assert(_history(graph).redo())
	await _settle()
	assert(group.attached_nodes.has(created.name) and created.get_parent() == graph)
	assert(_contains(group, created))

	# A node outside any NodeGroup still creates an ungrouped node.
	var loose = graph.add_node(1, '', Vector2(100, 700))
	graph._create_connected_copy(loose.name, 0)
	await _settle()
	for c in graph.get_connection_list():
		if c.from_node == loose.name:
			assert(graph._group_of(c.to_node) == null)

	for child_name in group.attached_nodes.duplicate():
		graph.detach_node_from_group(child_name, group.name)
	await get_tree().process_frame
	graph.queue_free()
	await get_tree().process_frame
	print('ARIADNE NODE GROUP TEST PASSED')
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().quit()
