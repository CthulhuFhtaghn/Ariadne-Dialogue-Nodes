@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred('_run')

func _run() -> void:
	var graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	get_tree().root.add_child(graph)
	graph.undo_redo = get_undo_redo()
	graph._on_character_variables_updated(['Who', 'Other'] as Array[String])
	var alice := AriadneCharacter.new()
	alice.name = 'Alice'
	var bob := AriadneCharacter.new()
	bob.name = 'Bob'
	graph._on_characters_updated([alice, bob] as Array[AriadneCharacter])
	var start = graph.add_node(0)
	start.set_ID('MAIN')
	var assign = graph.add_node(12)
	assert(assign.get_input_port_count() == 1 and assign.get_output_port_count() == 1)
	for step in 12:
		await get_tree().process_frame
		graph._refresh_output_icons()
	assert(absf(assign.get_input_port_position(0).y - assign.size.y * 0.5) < 2.0)
	assert(absf(assign.get_output_port_position(0).y - assign.size.y * 0.5) < 2.0)
	assert(assign.variable_selector.item_count == 3)
	assign._on_variable_selected(1)
	assign._on_speaker_selected(3)
	assert(assign.cur_speaker == alice)
	var first = graph.add_node(1)
	assert(first.speaker.get_popup().get_item_text(0) == 'Custom character')
	assert(first.speaker.get_popup().get_item_text(1) == 'Who')
	assert(first.speaker.get_popup().get_item_text(2) == 'Other')
	assert(first.speaker.get_popup().get_item_text(3) == 'Alice')
	first._on_speaker_selected(1)
	first.set_dialogue_text('First line')
	var change = graph.add_node(12)
	change._on_variable_selected(1)
	change._on_speaker_selected(4)
	var second = graph.add_node(1)
	second._on_speaker_selected(1)
	second.set_dialogue_text('Second line')
	graph.connect_node(start.name, 0, assign.name, 0)
	graph.connect_node(assign.name, 0, first.name, 0)
	graph.connect_node(first.name, 0, change.name, 0)
	graph.connect_node(change.name, 0, second.name, 0)
	var saved: AriadneDialogueData = graph.get_data()
	saved.characters = [alice, bob]
	assert(saved.character_variables == ['Who', 'Other'])
	assert(ResourceSaver.save(saved, 'user://character_variables_roundtrip.tres') == OK)
	var loaded = ResourceLoader.load('user://character_variables_roundtrip.tres', '', ResourceLoader.CACHE_MODE_IGNORE)
	graph.load_data(loaded)
	assert(graph.get_connection_list().size() == 4)
	var loaded_first = graph.get_node(NodePath(first.name))
	assert(loaded_first.cur_speaker_variable == 'Who')
	var loaded_assign = graph.get_node(NodePath(assign.name))
	assert(loaded_assign.get_input_port_count() == 1 and loaded_assign.get_output_port_count() == 1)
	assert(loaded_assign.variable_name == 'Who')
	assert(loaded_assign.cur_speaker.name == 'Alice')
	graph._select_elements([loaded_first, loaded_assign])
	graph._on_duplicate_nodes_request()
	for node in graph.selected_nodes:
		if node.name.begins_with('1_'):
			assert(node.cur_speaker_variable == 'Who')
		if node.name.begins_with('12_'):
			assert(node.variable_name == 'Who')
	var parser := AriadneDialogueParser.new()
	get_tree().root.add_child(parser)
	var seen: Array = []
	parser.dialogue_processed.connect(func(who, _text, _options): seen.append(who))
	parser.set_data(loaded)
	parser.start('MAIN')
	assert(seen.size() == 1 and seen[0].name == 'Alice')
	parser.select_option(0)
	assert(seen.size() == 2 and seen[1].name == 'Bob')
	assert(parser.character_variables['Who'].name == 'Bob')
	parser.set_data(loaded)
	assert(parser.character_variables.is_empty())
	parser.start('MAIN')
	assert(parser.character_variables['Who'].name == 'Alice')
	# Ordinary string speakers remain ordinary names.
	var legacy: Dictionary = loaded.nodes[loaded_first.name].duplicate(true)
	legacy.speaker = 'Who'
	parser._process_dialogue(legacy)
	assert(seen[-1] == 'Who')
	parser.queue_free()
	graph.queue_free()
	await get_tree().process_frame
	print('ARIADNE CHARACTER VARIABLES TEST PASSED')
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().quit()
