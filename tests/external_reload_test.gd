extends SceneTree

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


# Builds a small dialogue: Start -> line -> registered "change_map" signal.
func _fixture() -> AriadneDialogueData:
	var definition := AriadneDialogueSignal.new()
	definition.identifier = 'change_map'
	definition.value_type = TYPE_STRING
	var registered: Array[AriadneDialogueSignal] = [definition]
	var graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	root.add_child(graph)
	graph.load_data(AriadneDialogueData.new())
	graph._on_signals_updated(registered)
	var start = graph.add_node(0, '0_1', Vector2.ZERO)
	var line = graph.add_node(1, '1_1', Vector2(300, 0))
	var travel = graph.add_node(3, '3_1', Vector2(700, 0))
	await process_frame
	line.set_dialogue_text('Original line')
	travel._set_state('change_map', 'res://maps/test_map.tscn', false)
	graph.connect_node(start.name, 0, line.name, 0)
	graph.connect_node(line.name, 0, travel.name, 0)
	var data: AriadneDialogueData = graph.get_data()
	data.registered_signals = registered
	graph.queue_free()
	await process_frame
	return data


func _run() -> void:
	var editor = load('res://addons/ariadne_dialogue_nodes/Editor.tscn').instantiate()
	root.add_child(editor)
	var path := 'user://dialogue_external_reload.tres'
	var data := await _fixture()
	check(data.nodes['1_1'].link == '3_1', 'Fixture line links to the map signal')
	check(ResourceSaver.save(data, path) == OK, 'Create a temporary dialogue')
	editor.files.open_file(path)
	check(editor.graph.has_node('3_1'), 'Travel signal appears in the editor graph')
	check(editor.graph.get_node('3_1').signal_id == 'change_map', 'Signal selector loads change_map')
	editor.files.save_file()
	var saved = ResourceLoader.load(path, '', ResourceLoader.CACHE_MODE_IGNORE)
	check(saved.starts == data.starts, 'Saving preserves both dialogue entry points')
	for key in data.nodes:
		check(saved.nodes.get(key, {}) == data.nodes[key] or (saved.nodes.has(key) and saved.nodes[key].get('link') == data.nodes[key].get('link') and saved.nodes[key].get('options') == data.nodes[key].get('options')), 'Saving preserves node connections: ' + str(key))
	check(saved.nodes['3_1'].value == 'res://maps/test_map.tscn', 'Saving the graph preserves the destination')
	check(saved.registered_signals[0].identifier == 'change_map', 'Saving preserves the registered signal')
	# Change a file behind an already open graph, then save the project.
	saved.nodes['1_1'].dialogue = 'Changed externally before save'
	ResourceSaver.save(saved, path)
	editor.files.save_all()
	var after_save = ResourceLoader.load(path, '', ResourceLoader.CACHE_MODE_IGNORE)
	check(after_save.nodes['1_1'].dialogue == 'Changed externally before save', 'Project save does not overwrite a newer disk version with a clean stale graph')
	check(editor.graph.get_data().nodes['1_1'].dialogue == after_save.nodes['1_1'].dialogue, 'The visible graph refreshes from disk')
	check(editor.graph.get_data().starts == data.starts, 'Reloading preserves both dialogue entry points')
	check(editor.graph.get_data().nodes['1_1'].link == '3_1', 'Reloading preserves the travel connection')
	# Unsaved author edits must stay in memory until the author saves them.
	editor.files.set_modified(0, true)
	after_save.nodes['1_1'].dialogue = 'Another external edit'
	ResourceSaver.save(after_save, path)
	editor.files._process(1.1)
	check(editor.graph.get_data().nodes['1_1'].dialogue == 'Changed externally before save', 'Polling preserves unsaved graph edits')
	editor.files.set_modified(0, false)
	editor.files._process(1.1)
	check(editor.graph.get_data().nodes['1_1'].dialogue == 'Another external edit', 'Polling refreshes clean graphs automatically')
	# Inactive tabs have their graph and variables detached from the tree.
	var other_path := 'user://dialogue_external_reload_other.tres'
	ResourceSaver.save(after_save, other_path)
	editor.files.open_file(other_path)
	var current_graph = editor.graph
	after_save.nodes['1_1'].dialogue = 'Inactive tab updated'
	ResourceSaver.save(after_save, path)
	editor.files._process(1.1)
	var inactive: Dictionary = editor.files.get_item_metadata(0)
	check(inactive.graph.get_data().nodes['1_1'].dialogue == 'Inactive tab updated', 'Inactive graphs reload with their node fields initialized')
	check(editor.graph == current_graph and not editor.files.get_current_metadata().modified, 'Reloading an inactive tab preserves the active tab')
	for index in editor.files.item_count:
		var metadata: Dictionary = editor.files.get_item_metadata(index)
		if metadata.graph.get_parent() == null:
			metadata.graph.free()
		if metadata.variables.get_parent() == null:
			metadata.variables.free()
	editor.queue_free()
	await process_frame
	print('DIALOGUE EXTERNAL RELOAD: %s' % ('PASSED' if failures == 0 else '%d FAILURES' % failures))
	quit(0 if failures == 0 else 1)
