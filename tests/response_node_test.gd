@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred('_run')

func _run() -> void:
	var graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	get_tree().root.add_child(graph)
	graph.undo_redo = get_undo_redo()
	var start = graph.add_node(0)
	var dialogue = graph.add_node(1)
	var response = graph.add_node(10)
	var first = graph.add_node(1)
	var second = graph.add_node(1)
	start.set_ID('TEST')
	dialogue.set_speaker(null, 'Host')
	dialogue.set_dialogue_text('Choose one')
	first.set_dialogue_text('First')
	second.set_dialogue_text('Second')
	response.options[0].line_edit.text = 'Yes'
	response.options[0].line_edit.text_changed.emit('Yes')
	assert(response.options.size() == 2)
	response.options[1].line_edit.text = 'No'
	response.options[1].line_edit.text_changed.emit('No')
	assert(response.options.size() == 3)
	await get_tree().process_frame
	graph.connect_node(start.name, 0, dialogue.name, 0)
	graph.connect_node(dialogue.name, 0, response.name, 0)
	graph.connect_node(response.name, 0, first.name, 0)
	graph.connect_node(response.name, 1, second.name, 0)
	var data: AriadneDialogueData = graph.get_data()
	assert(data.nodes[response.name].options.size() == 2)
	var parser := AriadneDialogueParser.new()
	get_tree().root.add_child(parser)
	var events: Array = []
	parser.dialogue_processed.connect(func(speaker, text, options): events.append([speaker, text, options.duplicate()]))
	parser.set_data(data)
	parser.start('TEST')
	assert(events.size() == 1 and events[0][0] == 'Host' and events[0][1] == 'Choose one')
	assert(events[0][2] == ['Yes', 'No'])
	parser.select_option(1)
	assert(events.size() == 2 and events[1][1] == 'Second')
	graph.load_data(data)
	assert(graph.get_connection_list().size() == 4)
	parser.queue_free()
	graph.queue_free()
	print('ARIADNE RESPONSE NODE TEST PASSED')
