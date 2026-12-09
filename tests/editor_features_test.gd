@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred('_run')

func _run() -> void:
	var editor = load('res://addons/ariadne_dialogue_nodes/Editor.tscn').instantiate()
	get_tree().root.add_child(editor)
	editor.undo_redo = get_undo_redo()
	var data := AriadneDialogueData.new()
	var definition := AriadneDialogueSignal.new()
	definition.identifier = 'quest_started'
	definition.value_type = TYPE_INT
	data.registered_signals = [definition]
	editor.files.create_entry('feature.tres', 'user://feature.tres', data)
	await get_tree().process_frame
	assert(editor.tools_tabs.is_visible_in_tree() and editor.tools_tabs.size.y > 0)
	var graph = editor.graph
	var start = graph.add_node(0)
	start.set_ID('INTRO')
	var line = graph.add_node(1)
	line.set_speaker(null, 'Alice')
	line.set_dialogue_text('Hello there')
	var response = graph.add_node(10)
	var sig = graph.add_node(3)
	sig._on_signal_selected(1)
	sig._on_number_changed(42)
	var end = graph.add_node(1)
	end.set_dialogue_text('Farewell')
	response.options[0].line_edit.text = 'First'
	response.options[0].line_edit.text_changed.emit('First')
	response.options[1].line_edit.text = 'Second'
	response.options[1].line_edit.text_changed.emit('Second')
	await get_tree().process_frame
	graph.connect_node(start.name, 0, line.name, 0)
	graph.connect_node(line.name, 0, response.name, 0)
	graph.connect_node(response.name, 0, sig.name, 0)
	graph.connect_node(response.name, 1, end.name, 0)
	graph.connect_node(sig.name, 0, end.name, 0)
	var one = response.options[0]
	var two = response.options[1]
	response._on_move_requested(1, one)
	assert(response.options[0] == two and response.options[1] == one)
	assert(graph.get_connections(response.name, 0)[0].to_node == end.name)
	assert(graph.get_connections(response.name, 1)[0].to_node == sig.name)
	var history: UndoRedo = get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(response))
	assert(history.undo())
	assert(response.options[0] == one and graph.get_connections(response.name, 0)[0].to_node == sig.name)
	assert(history.redo())
	response._on_delete_requested(two)
	assert(response.options[0] == one and graph.get_connections(response.name, 0)[0].to_node == sig.name)
	assert(history.undo())
	assert(response.options[0] == two and graph.get_connections(response.name, 0)[0].to_node == end.name)
	assert(graph.get_connections(response.name, 1)[0].to_node == sig.name)
	one.line_edit.text = ''
	one.line_edit.text_changed.emit('')
	one._on_text_focus_exited()
	assert(not response.options.has(one))
	assert(history.undo())
	assert(response.options.has(one) and one.line_edit.text == 'First')
	assert(graph.get_connections(response.name, 1)[0].to_node == sig.name)
	var graph_copy = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	get_tree().root.add_child(graph_copy)
	graph_copy.load_data(graph.get_data())
	assert(graph_copy.get_connections(response.name, 0)[0].to_node == end.name)
	assert(graph_copy.get_connections(response.name, 1)[0].to_node == sig.name)
	graph_copy.queue_free()
	definition.identifier = 'renamed'
	assert(sig.signal_id == 'renamed' and sig.value == 42)
	definition.identifier = 'quest_started'
	assert(sig.signal_id == 'quest_started' and sig.value == 42)
	definition.identifier = 'renamed'
	EditorInterface.get_inspector().edit(data)
	data.registered_signals = []
	EditorInterface.get_inspector().property_edited.emit('registered_signals')
	assert(data.registered_signals.size() == 1)
	assert(editor.get_node('SignalRemoval').visible)
	assert(editor.get_node('SignalRemoval').dialog_text.contains(str(sig.name)))
	editor.files._on_signal_removal_confirmed()
	assert(data.registered_signals.is_empty() and sig.signal_id == 'renamed')
	var file_history: UndoRedo = get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(editor.files))
	assert(file_history.undo())
	assert(data.registered_signals.size() == 1 and sig.signal_id == 'renamed')
	editor.get_node('SignalRemoval').hide()
	editor._on_search_changed('hello')
	assert(editor.search_results.item_count == 1 and editor.search_results.get_item_metadata(0) == line.name)
	editor._on_search_result_selected(0)
	assert(line.selected)
	editor._on_search_changed('alice')
	assert(editor.search_results.item_count == 1)
	editor._on_search_changed('renamed')
	assert(editor.search_results.item_count == 1 and editor.search_results.get_item_metadata(0) == sig.name)
	assert(editor._validate_graph() > 0)
	assert(editor.problem_results.item_count > 0)
	var selected_problem := false
	for index in editor.problem_results.item_count:
		if not str(editor.problem_results.get_item_metadata(index)).is_empty():
			editor._on_problem_selected(index)
			selected_problem = true
			break
	assert(selected_problem)
	sig._set_state('missing_signal', 42, false)
	editor._validate_graph()
	var missing_detected := false
	for index in editor.problem_results.item_count:
		if editor.problem_results.get_item_text(index).contains('Unknown signal: missing_signal'):
			missing_detected = true
	assert(missing_detected)
	sig._set_state('renamed', 42, false)
	var duplicate_definition := AriadneDialogueSignal.new()
	duplicate_definition.identifier = 'renamed'
	data.registered_signals.append(duplicate_definition)
	editor.files._refresh_dialogue_properties()
	editor._validate_graph()
	var duplicate_detected := false
	for index in editor.problem_results.item_count:
		if editor.problem_results.get_item_text(index).contains('Duplicate signal identifier: renamed'):
			duplicate_detected = true
	assert(duplicate_detected)
	data.registered_signals.erase(duplicate_definition)
	editor.files._refresh_dialogue_properties()
	assert(not editor.get_node('SignalRemoval').visible)
	var duplicate = graph.add_node(0)
	duplicate.set_ID('INTRO')
	editor._validate_graph()
	var duplicate_start_detected := false
	for index in editor.problem_results.item_count:
		if editor.problem_results.get_item_text(index).contains('Duplicate start identifier: INTRO'):
			duplicate_start_detected = true
	assert(duplicate_start_detected)
	graph.deselect_all_nodes()
	graph.remove_from_starts(duplicate.name)
	duplicate.queue_free()
	await get_tree().process_frame
	editor.run_tree(graph.starts.find(start.name))
	assert(editor.run_confirmation.visible)
	editor._on_run_confirmed()
	assert(editor.trace_results.item_count >= 3)
	assert(response.selected)
	assert(editor.dialogue_box._dialogue_parser.is_running())
	editor.dialogue_box._dialogue_parser.select_option(1)
	assert(editor.trace_results.item_count >= 5)
	assert(editor.trace_results.get_item_text(editor.trace_results.item_count - 2).contains('Signal renamed'))
	assert(end.selected)
	var parser := AriadneDialogueParser.new()
	get_tree().root.add_child(parser)
	var branch_data := AriadneDialogueData.new()
	branch_data.starts = {'TEST': '0_1'}
	branch_data.nodes = {'0_1': {'link': '5_1'}, '5_1': {'condition': [], 'true': 'END', 'false': 'END'}}
	var branches: Array[String] = []
	parser.trace_event.connect(func(_node, description, _data): branches.append(description))
	parser.set_data(branch_data)
	parser.start('TEST')
	assert(branches == ['Condition: true'])
	parser.queue_free()
	var duplicate_graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	get_tree().root.add_child(duplicate_graph)
	for index in 2:
		var duplicate_start = duplicate_graph.add_node(0)
		duplicate_start.set_ID('DUPLICATE')
		var duplicate_line = duplicate_graph.add_node(1)
		duplicate_graph.connect_node(duplicate_start.name, 0, duplicate_line.name, 0)
	var saved: AriadneDialogueData = duplicate_graph.get_data()
	assert(saved.starts.size() == 1 and saved.strays.size() == 1)
	duplicate_graph.load_data(saved)
	assert(duplicate_graph.starts.size() == 2 and duplicate_graph.get_connection_list().size() == 2)
	duplicate_graph.queue_free()
	print('ARIADNE EDITOR FEATURES TEST PASSED')
	editor.queue_free()
