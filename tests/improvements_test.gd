extends SceneTree
## Covers: closing one modified tab, failed saves, unknown/custom node types,
## out-of-range answers, search dimming and the Show All view.

const CustomNodes := preload('res://addons/ariadne_dialogue_nodes/custom_nodes.gd')
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func _run() -> void:
	var editor = load('res://addons/ariadne_dialogue_nodes/Editor.tscn').instantiate()
	root.add_child(editor)
	await process_frame
	var files = editor.files
	var paths := ['user://improve_a.tres', 'user://improve_b.tres', 'user://improve_c.tres']
	for path in paths:
		ResourceSaver.save(AriadneDialogueData.new(), path)
		files.open_file(path)
	check(files.item_count == 3, 'Three dialogues open')

	# Closing one modified tab and discarding closes only that tab.
	files.switch_file(1)
	files.set_modified(1, true)
	files.close_file(1)
	check(files.item_count == 3 and files.deletion_queue == [paths[1]], 'Modified tab asks before closing')
	files._on_confirm_dialog_action('discard_file')
	check(files.item_count == 2, 'Discard closes only the asked tab, got %d tabs' % files.item_count)
	check(files.index_of_path(paths[0]) >= 0 and files.index_of_path(paths[2]) >= 0, 'Other tabs stay open')

	# Save then close for one tab keeps the rest.
	var idx: int = files.index_of_path(paths[2])
	files.switch_file(idx)
	files.set_modified(idx, true)
	files.close_file(idx)
	files._on_confirm_dialog_action('save_file')
	check(files.item_count == 1 and files.index_of_path(paths[0]) == 0, 'Save closes only the asked tab')

	# A failed save keeps the tab modified and reports false.
	var meta: Dictionary = files.get_item_metadata(0)
	meta['path'] = 'user://missing_dir/never/improve.tres'
	files.set_item_metadata(0, meta)
	files.set_modified(0, true)
	check(not files.save_file(0), 'save_file reports failure')
	check(files.get_item_metadata(0)['modified'], 'Failed save keeps the modified mark')
	var dialog = editor.get_node_or_null('SaveError')
	check(dialog != null and dialog.visible, 'Failed save shows an error dialog')
	files.set_modified(0, false)

	# Unknown node types survive a load/save round trip.
	var graph: GraphEdit = editor.graph
	var data := AriadneDialogueData.new()
	data.nodes['0_1'] = {'start_id': 'START', 'link': '14_1', 'offset': Vector2.ZERO}
	data.nodes['14_1'] = {'custom_field': 'kept', 'link': 'END', 'offset': Vector2(300, 0)}
	data.starts['START'] = '0_1'
	graph.load_data(data)
	await process_frame
	check(graph.has_node('14_1') and graph.get_node('14_1').title.begins_with('Unknown'), 'Unknown node gets a placeholder')
	var saved: AriadneDialogueData = graph.get_data()
	check(saved.nodes.has('14_1') and saved.nodes['14_1'].get('custom_field') == 'kept', 'Placeholder keeps the node data')

	# Custom node scenes and processors come from Project Settings.
	ProjectSettings.set_setting(CustomNodes.SCENES_SETTING, PackedStringArray(['', 'res://addons/ariadne_dialogue_nodes/nodes/CommentNode.tscn']))
	ProjectSettings.set_setting(CustomNodes.PROCESSORS_SETTING, PackedStringArray(['', 'res://addons/ariadne_dialogue_nodes/tests/fixtures/custom_processor.gd']))
	check(graph.node_scene(14) == load('res://addons/ariadne_dialogue_nodes/nodes/CommentNode.tscn'), 'Custom scene is used for its type')
	check(graph.node_scene(13) == CustomNodes.UnknownNodeScene, 'Unset custom type falls back to the placeholder')
	var menu := PopupMenu.new()
	graph.init_add_menu(menu)
	check(menu.get_item_index(14) >= 0 and menu.get_item_index(13) < 0, 'Add menu lists configured custom nodes only')
	menu.free()

	var parser := AriadneDialogueParser.new()
	root.add_child(parser)
	var run := AriadneDialogueData.new()
	run.starts['START'] = '0_1'
	run.nodes['0_1'] = {'start_id': 'START', 'link': '14_1'}
	run.nodes['14_1'] = {'link': '1_1'}
	run.nodes['1_1'] = {'speaker': '', 'dialogue': 'After custom', 'link': 'END'}
	parser.set_data(run)
	var lines := []
	parser.dialogue_processed.connect(func(_s, text, _o): lines.append(text))
	parser.start('START')
	check(parser.get_meta('custom_ran', false), 'Custom processor runs')
	check(lines == ['After custom'], 'Dialogue continues after the custom node')
	# Out-of-range answers are rejected instead of crashing.
	parser.select_option(1)
	check(parser.is_running(), 'Answer index equal to the count is rejected')
	parser.select_option(-1)
	check(parser.is_running(), 'Negative answer index is rejected')
	parser.stop()
	parser.queue_free()
	ProjectSettings.set_setting(CustomNodes.SCENES_SETTING, PackedStringArray())
	ProjectSettings.set_setting(CustomNodes.PROCESSORS_SETTING, PackedStringArray())

	# Search dims non-matching nodes and Enter jumps to matches.
	var plain := AriadneDialogueData.new()
	plain.nodes['2_1'] = {'comment': 'find the dragon', 'offset': Vector2.ZERO, 'size': Vector2(200, 100)}
	plain.nodes['2_2'] = {'comment': 'nothing here', 'offset': Vector2(3000, 2000), 'size': Vector2(200, 100)}
	plain.strays = ['2_1', '2_2']
	graph.load_data(plain)
	await process_frame
	editor.search_query.text = 'dragon'
	editor._on_search_changed('dragon')
	check(editor.search_results.item_count == 1, 'Search finds comment text')
	check(graph.get_node('2_1').modulate.a == 1.0 and graph.get_node('2_2').modulate.a < 1.0, 'Non-matching nodes are dimmed')
	editor._on_search_submitted('dragon')
	check(graph.get_node('2_1').selected, 'Enter selects the next match')
	editor._on_search_changed('')
	check(graph.get_node('2_2').modulate.a == 1.0, 'Clearing the search restores nodes')
	graph.size = Vector2(800, 600)
	editor.show_whole_graph()
	check(graph.zoom < 1.0, 'Show All zooms out to fit distant nodes')

	files.close_all(true)
	editor.queue_free()
	await process_frame
	print('ARIADNE IMPROVEMENTS TEST: %s' % ('PASSED' if failures == 0 else '%d FAILURES' % failures))
	quit(0 if failures == 0 else 1)
