@tool
extends EditorPlugin
func _enter_tree() -> void:
	call_deferred('_run')
func _run() -> void:
	var editor = load('res://addons/ariadne_dialogue_nodes/Editor.tscn').instantiate()
	get_tree().root.add_child(editor)
	editor.undo_redo = get_undo_redo()
	var data := AriadneDialogueData.new()
	data.starts = {'main': '0_1'}
	data.nodes = {'0_1': {'start_id':'main', 'link':'6_1', 'offset':Vector2.ZERO},
		'6_1': {'file_path':'', 'start_id':'main', 'link':'END', 'offset':Vector2(300,0)}}
	ResourceSaver.save(data, 'user://nest_validation.tres')
	editor.files.create_entry('nest_validation.tres', 'user://nest_validation.tres', data)
	var nest = editor.graph.get_node('6_1')
	assert(editor.files._check_nest_targets(0).is_empty())
	nest.set_ID('missing')
	var issues: Array = editor.files._check_nest_targets(0)
	assert(issues.size() == 1 and 'does not exist' in issues[0].message)
	editor.files.save_file()
	assert(editor.problem_results.get_item_text(editor.problem_results.item_count - 1).contains('missing'))
	nest.set_ID('')
	assert('empty' in editor.files._check_nest_targets(0)[0].message)
	nest.set_path('res://missing_dialogue.tres')
	nest.set_ID('external')
	assert('cannot be loaded' in editor.files._check_nest_targets(0)[0].message)
	var external := AriadneDialogueData.new()
	external.starts = {'external': '0_1'}
	external.nodes = {'0_1': {'start_id':'external', 'link':'END','offset':Vector2.ZERO}}
	ResourceSaver.save(external, 'user://nest_external.tres')
	nest.set_path('user://nest_external.tres')
	assert(editor.files._check_nest_targets(0).is_empty())
	nest.set_ID('missing_external')
	assert('does not exist' in editor.files._check_nest_targets(0)[0].message)
	nest.set_path('')
	nest.set_ID('main')
	assert(editor.files._check_nest_targets(0, 'user://new_path.tres').is_empty())
	editor.files.save_as('user://nest_saved_as.tres')
	assert(FileAccess.file_exists('user://nest_saved_as.tres'))
	print('ARIADNE NEST VALIDATION TEST PASSED')
	editor.queue_free()
	get_tree().quit()
