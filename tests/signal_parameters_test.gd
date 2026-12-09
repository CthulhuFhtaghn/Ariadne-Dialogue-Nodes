@tool
extends EditorPlugin

func _enter_tree() -> void:
	call_deferred('_run')

func _type(name: String, type: int) -> AriadneDialogueSignalParameter:
	var parameter := AriadneDialogueSignalParameter.new()
	parameter.name = name
	parameter.value_type = type
	return parameter

func _type_text(field: LineEdit, text: String) -> void:
	field.grab_focus()
	for letter in text:
		field.insert_text_at_caret(letter)
		field.text_changed.emit(field.text)
	assert(field.text == text)
	assert(field.caret_column == text.length())

func _run() -> void:
	var graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	get_tree().root.add_child(graph)
	graph.undo_redo = get_undo_redo()
	var legacy := AriadneDialogueSignal.new()
	legacy.identifier = 'old'
	legacy.value_type = TYPE_STRING
	var definition := AriadneDialogueSignal.new()
	definition.identifier = 'multi'
	definition.parameters = [_type('target', TYPE_STRING), _type('amount', TYPE_INT), _type('enabled', TYPE_BOOL), _type('factor', TYPE_FLOAT)]
	graph._on_signals_updated([legacy, definition] as Array[AriadneDialogueSignal])
	var node = graph.add_node(3)
	node._on_signal_selected(1)
	_type_text(node.string_value, 'abcd')
	assert(node.value == 'abcd')
	node._on_signal_selected(2)
	assert(node._parameter_fields.size() == 4)
	var field: LineEdit = node._parameter_fields.target
	_type_text(field, 'name')
	node._on_parameter_changed(12.0, 'amount', TYPE_INT)
	node._on_parameter_changed(true, 'enabled', TYPE_BOOL)
	node._on_parameter_changed(1.25, 'factor', TYPE_FLOAT)
	assert(node._parameter_fields.target == field)
	assert(node.value == {'target': 'name', 'amount': 12, 'enabled': true, 'factor': 1.25})
	var history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(node))
	assert(history.undo())
	assert(node.value.factor == 0.0 and node.value.amount == 12)
	assert(history.redo())
	assert(node.value.factor == 1.25)
	var data: AriadneDialogueData = graph.get_data()
	data.registered_signals = [legacy, definition]
	assert(ResourceSaver.save(data, 'user://signal_parameters.tres') == OK)
	var loaded = ResourceLoader.load('user://signal_parameters.tres', '', ResourceLoader.CACHE_MODE_IGNORE)
	assert(loaded.registered_signals[1].parameters.size() == 4)
	var fields: Dictionary = loaded.nodes[node.name]
	assert(fields.value == node.value)
	var parser := AriadneDialogueParser.new()
	get_tree().root.add_child(parser)
	parser.set_data(loaded)
	var received := []
	parser.dialogue_named_signal.connect(func(id, value): received.append([id, value]))
	parser._process_named_signal(fields)
	assert(received[0] == ['multi', node.value])
	parser._process_named_signal({'signal_name': 'old', 'value': 'string', 'link': 'END'})
	assert(received[1] == ['old', 'string'])
	parser.queue_free()
	graph.queue_free()
	await get_tree().process_frame
	print('ARIADNE SIGNAL PARAMETERS TEST PASSED')
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().quit()
