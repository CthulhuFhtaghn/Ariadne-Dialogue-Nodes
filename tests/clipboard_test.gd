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


func _count(graph: GraphEdit) -> int:
	var result := 0
	for node in graph.get_children():
		if node is GraphElement:
			result += 1
	return result


func _shortcut(key: Key, control := true) -> InputEventKey:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key
	event.ctrl_pressed = control
	return event


func _run() -> void:
	var graph = _graph()
	var character := AriadneCharacter.new()
	character.name = 'Speaker'
	graph._on_characters_updated([character] as Array[AriadneCharacter])
	var start = graph.add_node(0, '', Vector2(40, 80))
	start.set_ID('INTRO')
	var line = graph.add_node(1, '', Vector2(400, 80))
	line.set_dialogue_text('Copied dialogue')
	line.set_speaker(character)
	var response = graph.add_node(10, '', Vector2(800, 80))
	response._from_dict({'options': {
		0: {'text': 'Loop', 'link': 'END', 'condition': []},
		1: {'text': 'Leave', 'link': 'END', 'condition': []},
	}})
	var signal_node = graph.add_node(3, '', Vector2(1200, 80))
	signal_node._set_state('quest_started', 42, false)
	var external = graph.add_node(1, '', Vector2(800, 600))
	external.set_dialogue_text('Outside selection')
	var frame = graph.add_node(8, '', Vector2(380, 60))
	frame.title = 'Branch'
	frame.tint_color = Color.CORNFLOWER_BLUE
	graph.attach_node_to_frame(line.name, frame.name)
	graph.attach_node_to_frame(response.name, frame.name)
	graph.connect_node(start.name, 0, line.name, 0)
	graph.connect_node(line.name, 0, response.name, 0)
	graph.connect_node(response.name, 0, signal_node.name, 0)
	graph.connect_node(response.name, 1, external.name, 0)
	graph.connect_node(signal_node.name, 0, line.name, 0)
	for step in 8:
		await get_tree().process_frame
	graph._select_elements([start, signal_node, frame])
	assert(graph._selected_elements().size() == 5)
	var payload: Dictionary = graph._selection_data()
	assert(payload.connections.size() == 4)
	graph._on_duplicate_nodes_request()
	await _settle()
	assert(_count(graph) == 11)
	assert(graph.selected_nodes.size() == 5)
	assert(graph.get_connection_list().size() == 9)
	var clones: Array = graph.selected_nodes.duplicate()
	var cloned_start: GraphNode
	var cloned_line: GraphNode
	var cloned_response: GraphNode
	var cloned_frame: GraphFrame
	for node in clones:
		match int(String(node.name).split('_')[0]):
			0: cloned_start = node
			1: cloned_line = node
			8: cloned_frame = node
			10: cloned_response = node
	assert(cloned_start.start_id == 'INTRO_2')
	assert(cloned_line.dialogue.text == 'Copied dialogue')
	assert(cloned_line.cur_speaker == character)
	assert(cloned_line.position_offset == line.position_offset + Vector2(20, 20))
	assert(cloned_frame.attached_nodes.has(cloned_line.name))
	assert(cloned_frame.attached_nodes.has(cloned_response.name))
	assert(not cloned_frame.attached_nodes.has(line.name))
	assert(frame.attached_nodes == [line.name, response.name])
	assert(graph.get_connections(cloned_response.name, 1).is_empty())
	assert(_history(graph).undo())
	await _settle()
	assert(_count(graph) == 6 and graph.starts.size() == 1)
	assert(graph.get_connection_list().size() == 5)
	assert(_history(graph).redo())
	await _settle()
	assert(_count(graph) == 11 and graph.starts.size() == 2)
	assert(graph.get_connection_list().size() == 9)
	assert(cloned_frame.attached_nodes.size() == 2)
	# The deletion request's explicit list also expands frame contents.
	graph._on_delete_nodes_request([cloned_start.name, cloned_frame.name])
	await _settle()
	assert(_count(graph) == 7 and graph.get_connection_list().size() == 5)
	assert(_history(graph).undo())
	await _settle()
	assert(_count(graph) == 11 and graph.get_connection_list().size() == 9)
	assert(cloned_frame.attached_nodes.size() == 2)
	assert(_history(graph).redo())
	await _settle()
	assert(_count(graph) == 7)
	assert(_history(graph).undo())
	await _settle()
	# Cutting a node from a surviving frame restores boundary wires and membership.
	graph._select_elements([line])
	graph._run_edit_command(graph.EditCommand.CUT)
	await _settle()
	assert(not line.is_inside_tree())
	assert(not frame.attached_nodes.has(line.name))
	assert(graph.get_connection_list().size() == 6)
	assert(_history(graph).undo())
	await _settle()
	assert(line.get_parent() == graph and frame.attached_nodes.has(line.name))
	assert(graph.get_connection_list().size() == 9)
	assert(_history(graph).redo())
	await _settle()
	assert(not line.is_inside_tree())
	assert(_history(graph).undo())
	await _settle()
	# Transfer a cyclic fragment to a separate open dialogue graph.
	graph._select_elements([start, signal_node, frame])
	assert(graph._on_copy_nodes_request())
	var destination = _graph()
	assert(destination._has_clipboard_fragment())
	destination.cursor_pos = Vector2(200, 200)
	destination._on_paste_nodes_request(true)
	await _settle()
	assert(_count(destination) == 5)
	assert(destination.selected_nodes.size() == 5)
	assert(destination.get_connection_list().size() == 4)
	assert(destination.get_node(NodePath(destination.starts[0])).start_id == 'INTRO')
	var first_nodes: Array = destination.selected_nodes.duplicate()
	var first_origin: Vector2 = destination._selection_data().origin
	destination._on_paste_nodes_request(true)
	await _settle()
	assert(_count(destination) == 10)
	assert(destination._selection_data().origin == first_origin + Vector2(20, 20))
	assert(_history(destination).undo())
	await _settle()
	assert(_count(destination) == 5)
	assert(destination.selected_nodes == first_nodes)
	assert(_history(destination).redo())
	await _settle()
	assert(_count(destination) == 10)
	# Save/reload does not reconnect any boundary wire to an original node.
	var saved: AriadneDialogueData = destination.get_data()
	var reloaded = _graph()
	reloaded.load_data(saved)
	assert(_count(reloaded) == 10 and reloaded.get_connection_list().size() == 8)
	# Actual graph focus handles shortcuts; text fields and hidden graphs do not.
	destination.grab_focus()
	assert(destination._handle_edit_shortcut(_shortcut(KEY_A)))
	assert(destination.selected_nodes.size() == 10)
	var pasted_line: GraphNode
	for node in first_nodes:
		if int(String(node.name).split('_')[0]) == 1:
			pasted_line = node
	pasted_line.dialogue.grab_focus()
	for key in [KEY_C, KEY_X, KEY_V, KEY_A, KEY_D, KEY_DELETE, KEY_Z]:
		assert(not destination._handle_edit_shortcut(_shortcut(key, key != KEY_DELETE)))
	destination.grab_focus()
	var physical := _shortcut(KEY_NONE)
	physical.physical_keycode = KEY_C
	assert(destination._handle_edit_shortcut(physical))
	var repeated := _shortcut(KEY_D)
	repeated.echo = true
	assert(not destination._handle_edit_shortcut(repeated))
	destination.hide()
	assert(not destination._handle_edit_shortcut(_shortcut(KEY_X)))
	destination.show()
	# Menu commands use the selection captured when the popup was opened.
	destination._select_elements([pasted_line])
	destination._context_selection = [pasted_line]
	destination.deselect_all_nodes()
	destination.popup_menu.id_pressed.emit(destination.EditCommand.COPY)
	assert(destination._has_clipboard_fragment())
	var menu_target = _graph()
	menu_target.popup_menu.id_pressed.emit(menu_target.EditCommand.PASTE)
	await _settle()
	assert(_count(menu_target) == 1)
	assert(menu_target.selected_nodes[0].dialogue.text == 'Copied dialogue')
	# Runtime/no-history path must also maintain selection, starts and dirty state.
	var plain = _graph()
	plain.undo_redo = null
	var changes := [0]
	plain.modified.connect(func(): changes[0] += 1)
	plain._paste_data(payload, Vector2.ZERO, 'Paste')
	await _settle()
	plain._on_duplicate_nodes_request()
	await _settle()
	assert(_count(plain) == 10 and plain.selected_nodes.size() == 5)
	plain._on_delete_nodes_request([])
	await _settle()
	assert(_count(plain) == 5 and plain.starts.size() == 1 and changes[0] == 3)
	# Exercise every serialized node type, not just dialogue and response nodes.
	var all_types = _graph()
	for type in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]:
		all_types.add_node(type, '', Vector2(type * 350, 100))
	all_types._run_edit_command(all_types.EditCommand.SELECT_ALL)
	all_types._on_duplicate_nodes_request()
	await _settle()
	assert(_count(all_types) == 22 and all_types.selected_nodes.size() == 11)
	assert(_history(all_types).undo())
	await _settle()
	assert(_count(all_types) == 11)
	assert(_history(all_types).redo())
	await _settle()
	assert(_count(all_types) == 22)
	await get_tree().process_frame
	for test_graph in [plain, reloaded, destination, graph, all_types, menu_target]:
		for element in test_graph.get_children():
			if element is GraphFrame:
				for child_name in element.attached_nodes.duplicate():
					test_graph.detach_node_from_frame(child_name, element.name)
	await get_tree().process_frame
	for test_graph in [plain, reloaded, destination, graph, all_types, menu_target]:
		test_graph.queue_free()
	await get_tree().process_frame
	print('ARIADNE CLIPBOARD TEST PASSED')
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().quit()


func _settle() -> void:
	# Allow GraphEdit to finish its deferred draw ordering between user actions.
	await get_tree().process_frame
	await get_tree().process_frame
