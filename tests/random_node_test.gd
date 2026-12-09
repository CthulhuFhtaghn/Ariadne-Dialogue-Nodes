@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred('_run')

func _run() -> void:
	TranslationServer.set_locale('en')
	var graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	get_tree().root.add_child(graph)
	graph.undo_redo = get_undo_redo()
	var start = graph.add_node(0)
	start.set_ID('MAIN')
	var random = graph.add_node(11)
	var first = graph.add_node(1)
	first.set_dialogue_text('A')
	var second = graph.add_node(1)
	second.set_dialogue_text('B')
	graph._on_connection_request(start.name, 0, random.name, 0)
	assert(random.weights == [1.0])
	assert(not random.rows[0].get_child(0).visible and not random.rows[0].get_child(1).visible)
	graph._on_connection_request(random.name, 0, first.name, 0)
	assert(random.rows.size() == 2)
	graph._on_connection_request(random.name, 1, second.name, 0)
	assert(random.rows.size() == 3)
	assert(random.rows[0].get_child(0).visible)
	assert(not random.rows[2].get_child(0).visible and not random.rows[2].get_child(1).visible)
	random._on_name_changed('First branch', 0)
	random._on_weight_changed(3.0, 1)
	var history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(random))
	assert(history.undo())
	assert(random.weights[1] == 1.0)
	assert(history.redo())
	assert(random.weights[1] == 3.0)
	var saved: AriadneDialogueData = graph.get_data()
	assert(ResourceSaver.save(saved, 'user://random_roundtrip.tres') == OK)
	var data = ResourceLoader.load('user://random_roundtrip.tres', '', ResourceLoader.CACHE_MODE_IGNORE)
	graph.load_data(data)
	assert(graph.get_connection_list().size() == 3)
	random = graph.get_node(NodePath(random.name))
	assert(random.weights == [1.0, 3.0, 1.0])
	assert(random.output_names[0] == 'First branch')
	assert(not random.rows[-1].get_child(0).visible)
	random._on_add_output()
	assert(random.created_outputs == [true, true, true, false])
	assert(history.undo())
	assert(random.created_outputs == [true, true, false])
	graph._select_elements([random, graph.get_node(NodePath(first.name)), graph.get_node(NodePath(second.name))])
	graph._on_duplicate_nodes_request()
	var clone: GraphNode
	for node in graph.selected_nodes:
		if node.name.begins_with('11_'):
			clone = node
	assert(clone.weights == random.weights)
	assert(clone.output_names == random.output_names)
	assert(graph.get_connections(clone.name).size() == 2)
	var parser := AriadneDialogueParser.new()
	get_tree().root.add_child(parser)
	var counts := {'A': 0, 'B': 0}
	parser.dialogue_processed.connect(func(_speaker, text, _options): counts[text] += 1)
	parser.set_data(data)
	seed(1701)
	for i in 4000:
		parser.start('MAIN')
	assert(counts.B > 2800 and counts.B < 3200)
	print('RANDOM WEIGHTS ', counts)
	var fields: Dictionary = data.nodes[random.name]
	fields.outputs[0].weight = 0.0
	fields.outputs[1].weight = 1.0
	counts.A = 0
	counts.B = 0
	for i in 100:
		parser.start('MAIN')
	assert(counts.A == 0 and counts.B == 100)
	fields.outputs[1].weight = 0.0
	parser.start('MAIN')
	assert(not parser.is_running())
	fields.outputs[0].weight = 1e308
	fields.outputs[1].weight = 1e308
	parser.start('MAIN')
	assert(counts.A + counts.B == 101)
	parser.queue_free()
	graph.queue_free()
	await get_tree().process_frame
	print('ARIADNE RANDOM NODE TEST PASSED')
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().quit()
