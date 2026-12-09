@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred('_run')

func _run() -> void:
	var editor = load('res://addons/ariadne_dialogue_nodes/Editor.tscn').instantiate()
	get_tree().root.add_child(editor)
	editor.undo_redo = get_undo_redo()
	var data := AriadneDialogueData.new()
	var character := AriadneCharacter.new()
	character.name = 'Alice'
	data.characters = [character]
	var types := [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING]
	for type in types:
		var definition := AriadneDialogueSignal.new()
		definition.identifier = 'signal_' + str(type)
		definition.value_type = type
		data.registered_signals.append(definition)
	editor.files.create_entry('one.tres', 'user://one.tres', data)
	assert(editor.files.get_current_metadata().data == data)
	assert(editor.graph.last_character_list[0] == character)
	assert(editor.graph.registered_signals.size() == 5)
	var graph = editor.graph
	var menu := PopupMenu.new()
	graph.add_child(menu)
	graph.init_add_menu(menu)
	assert(menu.get_item_index(9) == -1)
	assert(menu.get_item_index(3) >= 0 and menu.get_item_index(10) >= 0)
	var old_signal = graph.add_node(9)
	old_signal._from_dict({'signal_name': 'old_name', 'value': 'old_value', 'link': 'END'})
	assert(old_signal.title == 'Signal')
	assert(old_signal._to_dict(graph).signal_name == 'old_name')
	assert(old_signal._to_dict(graph).value == 'old_value')
	graph.deselect_all_nodes()
	old_signal.queue_free()
	await get_tree().process_frame
	var start = graph.add_node(0)
	start.set_ID('TEST')
	var node = graph.add_node(3)
	var expected = [null, true, 42, 3.25, 'hello']
	for index in types.size():
		node._on_signal_selected(index + 1)
		match types[index]:
			TYPE_BOOL: node._on_boolean_changed(expected[index])
			TYPE_INT, TYPE_FLOAT: node._on_number_changed(expected[index])
			TYPE_STRING: node._on_string_changed(expected[index])
		var encoded: Dictionary = node._to_dict(graph)
		assert(encoded.signal_name == 'signal_' + str(types[index]))
		assert(typeof(encoded.value) == types[index] and encoded.value == expected[index])
		var parsed := AriadneDialogueParser.new()
		get_tree().root.add_child(parsed)
		var current := AriadneDialogueData.new()
		current.starts = {'TEST': '0_1'}
		current.nodes = {'0_1': {'link': '3_1'}, '3_1': encoded}
		var emitted: Array = []
		parsed.dialogue_named_signal.connect(func(identifier, value): emitted.append([identifier, value]))
		parsed.set_data(current)
		parsed.start('TEST')
		assert(emitted.size() == 1 and emitted[0][0] == encoded.signal_name)
		assert(typeof(emitted[0][1]) == types[index] and emitted[0][1] == expected[index])
		parsed.queue_free()
	graph.connect_node(start.name, 0, node.name, 0)
	editor.files.save_file()
	var loaded = ResourceLoader.load('user://one.tres', '', ResourceLoader.CACHE_MODE_IGNORE)
	assert(loaded is AriadneDialogueData and loaded.registered_signals.size() == 5)
	assert(loaded.characters[0].name == 'Alice')
	var other := AriadneDialogueData.new()
	editor.files.create_entry('two.tres', 'user://two.tres', other)
	assert(editor.files.get_current_metadata().data == other)
	editor.files.switch_file(0)
	assert(editor.files.get_current_metadata().data == data)
	assert(editor.graph.registered_signals.size() == 5)
	data.registered_signals[2].identifier = 'changed'
	assert(editor.files.get_current_metadata().modified)
	assert(node.selector.get_item_text(3) == 'changed')
	for display_script in [load('res://addons/ariadne_dialogue_nodes/objects/DialogueBox.gd'), load('res://addons/ariadne_dialogue_nodes/objects/DialogueBubble.gd')]:
		var display = display_script.new()
		get_tree().root.add_child(display)
		var relayed: Array = []
		display.dialogue_named_signal.connect(func(identifier, value): relayed.append([identifier, value]))
		display._on_dialogue_named_signal('test', 42)
		assert(relayed == [['test', 42]])
		display.queue_free()
	var legacy_parser := AriadneDialogueParser.new()
	get_tree().root.add_child(legacy_parser)
	var legacy_data := AriadneDialogueData.new()
	legacy_data.starts = {'TEST': '0_1'}
	legacy_data.nodes = {'0_1': {'link': '3_1'}, '3_1': {'signalValue': 'old', 'link': 'END'}}
	var legacy_values: Array = []
	legacy_parser.dialogue_signal.connect(func(value): legacy_values.append(value))
	legacy_parser.set_data(legacy_data)
	legacy_parser.start('TEST')
	assert(legacy_values == ['old'])
	legacy_parser.queue_free()
	for index in editor.files.item_count:
		var metadata: Dictionary = editor.files.get_item_metadata(index)
		if metadata.graph.get_parent() == null:
			metadata.graph.queue_free()
		if metadata.variables.get_parent() == null:
			metadata.variables.queue_free()
	editor.queue_free()
	print('ARIADNE DIALOGUE PROPERTIES SIGNALS TEST PASSED')
