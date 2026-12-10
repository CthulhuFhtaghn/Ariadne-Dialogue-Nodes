@tool
extends ItemList


signal file_list_changed
signal file_switched

@export var editor: Control
@export var workspace: Control
@export var data_container: Control

@onready var popup_menu := $PopupMenu
@onready var new_dialog := $NewDialog
@onready var save_as_dialog := $SaveDialog
@onready var open_dialog := $OpenDialog
@onready var confirm_dialog := $ConfirmationDialog

const VariablesScene := preload('res://addons/ariadne_dialogue_nodes/editor/Variables.tscn')
const GraphScene := preload('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn')

var file_icon := preload('res://addons/ariadne_dialogue_nodes/icons/Script.svg')
var cur_idx := -1
## Paths of modified dialogues waiting for the Save/Discard answer.
var deletion_queue := []
var _close_all_pending := false
var _watched_resources: Array[Resource] = []
var _signal_names := {}
var _known_signals: Array[AriadneDialogueSignal] = []
var _observed_data: AriadneDialogueData
var _pending_signal_list: Array[AriadneDialogueSignal] = []
var _pending_signal_data: AriadneDialogueData
var _allow_signal_list_change := false
var _disk_check_elapsed := 0.0


func _ready() -> void:
	confirm_dialog.get_ok_button().hide()
	confirm_dialog.add_button('Save', true, 'save_file')
	confirm_dialog.add_button('Discard', true, 'discard_file')
	confirm_dialog.add_cancel_button('Cancel')
	
	if Engine.is_editor_hint():
		EditorInterface.get_inspector().property_edited.connect(_on_inspector_property_edited)
	editor.get_node('SignalRemoval').confirmed.connect(_on_signal_removal_confirmed)
	editor.get_node('SignalRemoval').canceled.connect(_on_signal_removal_canceled)


func _exit_tree() -> void:
	_unwatch_resources()
	_observed_data = null
	_known_signals.clear()
	_signal_names.clear()
	if Engine.is_editor_hint():
		var inspector := EditorInterface.get_inspector()
		if inspector.property_edited.is_connected(_on_inspector_property_edited):
			inspector.property_edited.disconnect(_on_inspector_property_edited)


func _process(delta: float) -> void:
	# Open graphs are separate from the resource cache. Refresh clean tabs when
	# another editor changes their file instead of saving the stale graph over it.
	_disk_check_elapsed += delta
	if _disk_check_elapsed < 1.0:
		return
	_disk_check_elapsed = 0.0
	for idx in item_count:
		_reload_external_file(idx)


func _reload_external_file(idx: int) -> void:
	var metadata: Dictionary = get_item_metadata(idx)
	if metadata['modified']:
		return
	var path: String = metadata['path']
	if not FileAccess.file_exists(path):
		return
	var disk_hash := FileAccess.get_md5(path)
	if disk_hash == metadata.get('disk_hash', ''):
		return
	var data := ResourceLoader.load(path, '', ResourceLoader.CACHE_MODE_IGNORE) as AriadneDialogueData
	if data == null:
		return
	if idx == cur_idx:
		_unwatch_resources()
	metadata['data'] = data
	metadata['graph'].set_block_signals(true)
	metadata['variables'].set_block_signals(true)
	var detached_graph: bool = metadata['graph'].get_parent() == null
	var detached_variables: bool = metadata['variables'].get_parent() == null
	if detached_graph:
		add_child(metadata['graph'])
	if detached_variables:
		add_child(metadata['variables'])
	metadata['graph'].load_data(data)
	metadata['variables'].load_data(data.variables)
	if detached_graph:
		remove_child(metadata['graph'])
	if detached_variables:
		remove_child(metadata['variables'])
	metadata['graph'].set_block_signals(false)
	metadata['variables'].set_block_signals(false)
	metadata['disk_hash'] = disk_hash
	set_item_metadata(idx, metadata)
	if idx == cur_idx:
		_refresh_dialogue_properties(false)
		file_switched.emit()
	set_modified(idx, false)


func create_entry(file_name: String, path: String, data: AriadneDialogueData) -> void:
	var new_idx: int = item_count
	
	# check if the file is already loaded
	var already_loaded := false
	for idx in range(item_count):
		if get_item_metadata(idx)['path'] == path:
			new_idx = idx
			already_loaded = true
	
	if not already_loaded:
		var metadata := {
			'display_name': file_name,
			'path': path,
			'data': data,
			'variables': null,
			'graph': null,
			'modified': false,
			'disk_hash': FileAccess.get_md5(path)
			}
		
		# create graph node for this file
		var graph := GraphScene.instantiate()
		add_child(graph)
		graph.undo_redo = editor.undo_redo
		graph.modified.connect(_on_data_modified)
		graph.load_data(data)
		remove_child(graph)
		metadata['graph'] = graph
		
		# create variables node for this file
		var variables := VariablesScene.instantiate()
		add_child(variables)
		variables.undo_redo = editor.undo_redo
		variables.modified.connect(_on_data_modified)
		variables.load_data(data.variables)
		remove_child(variables)
		metadata['variables'] = variables
	
		# add new item and set metadata
		add_item(file_name, file_icon)
		set_item_metadata(new_idx, metadata)
	
		# change display name if the file name is already in use
		for idx in range(item_count):
			if idx != new_idx and get_item_text(idx) == file_name:
				show_dir(idx)
				show_dir(new_idx)
	
	if cur_idx == -1:
		switch_file(new_idx)
	else:
		_on_file_selected(new_idx)
	
	data_container.show()
	file_list_changed.emit()


func show_dir(idx: int) -> void:
	var metadata := get_item_metadata(idx)
	var parts: Array = metadata['path'].split('/')
	if parts[-2] != '':
		var display_name: String= parts[-2] + '/' + parts[-1]
		metadata['display_name'] = display_name
		set_item_text(idx, display_name)
		set_item_metadata(idx, metadata)


func new_file(path: String) -> void:
	var file_name: String = path.split('/')[-1]
	var data := AriadneDialogueData.new()
	
	# save dialogue data to file
	if not _save_resource(data, path):
		return
	# create entry for file
	create_entry(file_name, path, data)
	
	if editor._debug:
		print('File created: ', path)


func open_file(path: String) -> void:
	var file_name: String = path.split('/')[-1]
	var data := ResourceLoader.load(path, '', ResourceLoader.CACHE_MODE_IGNORE)
	if not data is AriadneDialogueData:
		printerr('File is not supported!')
		return
	
	# create entry for file
	create_entry(file_name, path, data)
	
	if editor._debug:
		print('File opened: ', path)


## Saves the dialogue in tab [param idx]. Returns false, and keeps the tab
## marked as modified, when the file could not be written.
func save_file(idx := cur_idx) -> bool:
	if idx < 0: return false
	_reload_external_file(idx)
	_check_nest_targets(idx, "", true)
	if idx == cur_idx:
		editor._validate_graph(false)
	
	var metadata := get_item_metadata(idx)
	
	var data: AriadneDialogueData = metadata['data']
	var graph_data: AriadneDialogueData = metadata['graph'].get_data()
	data.starts = graph_data.starts
	data.nodes = graph_data.nodes
	data.strays = graph_data.strays
	data.variables = metadata['variables'].get_data()
	
	# save to file
	if not _save_resource(data, metadata['path']):
		return false
	metadata['disk_hash'] = FileAccess.get_md5(metadata['path'])
	set_item_metadata(idx, metadata)
	
	# toggle modified flag
	set_modified(idx, false)
	
	if editor._debug:
		print('File saved: ', metadata['path'])
	return true


## Writes [param data] to [param path] and reports a failure loudly.
func _save_resource(data: Resource, path: String) -> bool:
	var error := ResourceSaver.save(data, path)
	if error == OK:
		return true
	var message := 'Could not save dialogue %s: %s. The changes are still open in the editor.' % [path, error_string(error)]
	push_error(message)
	var dialog: AcceptDialog = editor.get_node_or_null('SaveError')
	if dialog == null:
		dialog = AcceptDialog.new()
		dialog.name = 'SaveError'
		dialog.title = 'Save failed'
		editor.add_child(dialog)
	dialog.dialog_text = message
	dialog.popup_centered()
	return false


func save_as(path: String) -> void:
	if cur_idx < 0:
		return
	_check_nest_targets(cur_idx, path, true)
	editor._validate_graph(false)
	var file_name: String = path.split('/')[-1]
	var metadata := get_item_metadata(cur_idx)
	
	var data: AriadneDialogueData = metadata['graph'].get_data()
	data.characters = metadata['data'].characters.duplicate()
	data.character_variables = metadata['data'].character_variables.duplicate()
	data.registered_signals = metadata['data'].registered_signals.duplicate()
	data.variables = metadata['variables'].get_data()
	# save dialogue data to file
	if not _save_resource(data, path):
		return
	# create entry for file
	create_entry(file_name, path, data)
	
	if editor._debug:
		print('File saved as: ', path)


func save_all(only_modified := false) -> void:
	for idx in range(item_count):
		if not only_modified or get_item_metadata(idx)["modified"]:
			save_file(idx)


func close_file(idx := cur_idx, force := false) -> void:
	if item_count == 0: return
	
	idx = wrapi(idx, 0, item_count)
	var metadata := get_item_metadata(idx)
	var closed_before_current := cur_idx >= 0 and idx < cur_idx

	if metadata['modified'] and not force:
		# Ask about this file only; Save/Discard then close just this file.
		deletion_queue = [metadata['path']]
		_close_all_pending = false
		_ask_to_save()
		return
	
	if idx == cur_idx:
		if item_count == 1:
			_unwatch_resources()
			cur_idx = -1
		elif idx == 0:
			switch_file(1)
			cur_idx = 0
		else:
			switch_file(idx - 1)
	
	if workspace == metadata['graph'].get_parent():
		workspace.remove_child(metadata['graph'])
	metadata['graph'].queue_free()
	if data_container == metadata['variables'].get_parent():
		data_container.remove_child(metadata['variables'])
	metadata['variables'].queue_free()
	remove_item(idx)
	if closed_before_current:
		cur_idx -= 1
	
	if item_count == 0: data_container.hide()
	
	file_list_changed.emit()
	
	if editor._debug:
		print('File closed: ', metadata['path'])


func close_all(force := false) -> void:
	# check any modified files
	deletion_queue.clear()
	if not force:
		for idx in range(item_count):
			if get_item_metadata(idx)['modified']:
				deletion_queue.append(get_item_metadata(idx)['path'])
	if deletion_queue.size() > 0:
		_close_all_pending = true
		_ask_to_save()
		return
	
	_unwatch_resources()
	for idx in range(item_count):
		close_file(item_count - 1, true)


func _ask_to_save() -> void:
	var names := PackedStringArray()
	for path in deletion_queue:
		names.append(String(path).get_file())
	confirm_dialog.dialog_text = 'Save changes to %s before closing?' % ', '.join(names)
	confirm_dialog.popup_centered()


## Returns the tab index of the dialogue at [param path], or -1.
func index_of_path(path: String) -> int:
	for idx in item_count:
		if get_item_metadata(idx)['path'] == path:
			return idx
	return -1


func switch_file(idx: int, ensure_path := '') -> void:
	if item_count == 0 or idx > item_count:
		return
	
	idx = wrapi(idx, 0, item_count)
	var new_metadata := get_item_metadata(idx)
	
	# ensure the path is the same
	if ensure_path != '' and new_metadata['path'] != ensure_path:
		return
	if _pending_signal_data:
		editor.get_node('SignalRemoval').hide()
		_on_signal_removal_canceled()
	
	# remove previous nodes if any and update character metadata
	if cur_idx > -1:
		var cur_metadata := get_item_metadata(cur_idx)
		if workspace.has_node('Graph'):
			editor.add_menu.get_popup().id_pressed.disconnect(cur_metadata['graph']._on_add_menu_pressed)
			workspace.remove_child(cur_metadata['graph'])
		if data_container.has_node('Variables'):
			data_container.remove_child(cur_metadata['variables'])
	_unwatch_resources()
	
	# add new nodes
	workspace.add_child(new_metadata['graph'])
	editor.add_menu.get_popup().id_pressed.connect(new_metadata['graph']._on_add_menu_pressed)
	data_container.add_child(new_metadata['variables'])
	
	cur_idx = idx
	select(idx)
	_refresh_dialogue_properties(false)
	
	file_switched.emit()


func _unwatch_resources() -> void:
	for resource in _watched_resources:
		if not is_instance_valid(resource): continue
		if resource is AriadneDialogueSignal:
			var callback := _on_signal_definition_changed.bind(resource)
			if resource.changed.is_connected(callback): resource.changed.disconnect(callback)
		elif resource.changed.is_connected(_on_dialogue_resource_changed):
			resource.changed.disconnect(_on_dialogue_resource_changed)
	_watched_resources.clear()


func _refresh_dialogue_properties(mark_modified := true) -> void:
	if cur_idx < 0 or cur_idx >= item_count:
		return
	var metadata := get_item_metadata(cur_idx)
	var data: AriadneDialogueData = metadata['data']
	if data != _observed_data:
		_observed_data = data
		_known_signals = data.registered_signals.duplicate()
		_signal_names.clear()
	elif not _allow_signal_list_change:
		var removed: Array[AriadneDialogueSignal] = []
		for definition in _known_signals:
			if definition and not data.registered_signals.has(definition): removed.append(definition)
		var used := _signal_uses(metadata['graph'], removed, data.registered_signals)
		if not used.is_empty():
			_pending_signal_list = data.registered_signals.duplicate()
			_pending_signal_data = data
			data.registered_signals = _known_signals.duplicate()
			data.notify_property_list_changed()
			var dialog: ConfirmationDialog = editor.get_node('SignalRemoval')
			dialog.dialog_text = 'These signal nodes will lose their registered signal:\n\n' + '\n'.join(used) + '\n\nRemove the signal anyway?'
			dialog.popup_centered()
	_known_signals = data.registered_signals.duplicate()
	_unwatch_resources()
	var resources: Array[Resource] = [data]
	for character in data.characters:
		if character and not resources.has(character):
			resources.append(character)
	for definition in data.registered_signals:
		if definition and not resources.has(definition):
			resources.append(definition)
		if definition:
			for parameter in definition.parameters:
				if parameter and not resources.has(parameter):
					resources.append(parameter)
	for resource in resources:
		if resource is AriadneDialogueSignal:
			resource.changed.connect(_on_signal_definition_changed.bind(resource))
			_signal_names[resource] = resource.identifier
		else:
			resource.changed.connect(_on_dialogue_resource_changed)
	_watched_resources = resources
	metadata['graph']._on_character_variables_updated(data.character_variables)
	metadata['graph']._on_characters_updated(data.characters)
	metadata['graph']._on_signals_updated(data.registered_signals)
	if mark_modified:
		_on_data_modified()


func _on_dialogue_resource_changed() -> void:
	_refresh_dialogue_properties()


func _signal_uses(graph: GraphEdit, definitions: Array[AriadneDialogueSignal], remaining: Array[AriadneDialogueSignal]) -> PackedStringArray:
	var result := PackedStringArray()
	for node in graph.get_children():
		if not node.has_method('set_registered_signals'): continue
		for definition in definitions:
			var still_registered := false
			for other in remaining:
				if other and other.identifier == definition.identifier:
					still_registered = true
					break
			if not still_registered and not definition.identifier.is_empty() and node.signal_id == definition.identifier:
				result.append('%s (%s): %s' % [node.title, node.name, definition.identifier])
	return result


func _on_signal_definition_changed(definition: AriadneDialogueSignal) -> void:
	if cur_idx < 0: return
	var old_name: String = _signal_names.get(definition, definition.identifier)
	var new_name := definition.identifier
	var data: AriadneDialogueData = get_item_metadata(cur_idx)['data']
	var ambiguous := false
	for other in data.registered_signals:
		if other and other != definition and other.identifier == old_name:
			ambiguous = true
	if old_name != new_name and not old_name.is_empty() and not ambiguous:
		for node in get_item_metadata(cur_idx)['graph'].get_children():
			if node.has_method('set_registered_signals') and node.signal_id == old_name:
				node._set_state(new_name, node.value, node.legacy)
	_refresh_dialogue_properties()


func _set_signal_list(data: AriadneDialogueData, definitions: Array[AriadneDialogueSignal]) -> void:
	_allow_signal_list_change = true
	data.registered_signals = definitions.duplicate()
	data.notify_property_list_changed()
	if data == _observed_data:
		_refresh_dialogue_properties()
	else:
		for index in item_count:
			if get_item_metadata(index)['data'] == data:
				set_modified(index, true)
				break
	_allow_signal_list_change = false


func _on_signal_removal_confirmed() -> void:
	if cur_idx < 0 or _pending_signal_data != get_item_metadata(cur_idx)['data']: return
	var data: AriadneDialogueData = get_item_metadata(cur_idx)['data']
	var previous := data.registered_signals.duplicate()
	var next := _pending_signal_list.duplicate()
	_pending_signal_list.clear()
	_pending_signal_data = null
	if editor.undo_redo:
		editor.undo_redo.create_action('Remove registered signal')
		editor.undo_redo.add_do_method(self, '_set_signal_list', data, next)
		editor.undo_redo.add_undo_method(self, '_set_signal_list', data, previous)
		editor.undo_redo.commit_action()
	else:
		_set_signal_list(data, next)


func _on_signal_removal_canceled() -> void:
	_pending_signal_list.clear()
	_pending_signal_data = null


func _on_inspector_property_edited(_property: String) -> void:
	if cur_idx >= 0 and EditorInterface.get_inspector().get_edited_object() == get_item_metadata(cur_idx)['data']:
		_refresh_dialogue_properties()


func set_modified(idx: int, value: bool) -> void:
	if cur_idx == -1:
		return
	
	var metadata := get_item_metadata(idx)
	metadata['modified'] = value
	set_item_metadata(idx, metadata)
	var suffix := '(*)' if value else ''
	set_item_text(idx, metadata['display_name'] + suffix)


func get_current_metadata() -> Dictionary:
	if cur_idx == -1: return {}
	
	return get_item_metadata(cur_idx)


func _on_empty_clicked(at_pos: Vector2, mouse_button_index: int) -> void:
	if mouse_button_index == MOUSE_BUTTON_RIGHT:
		var pop_pos := at_pos + global_position
		if not EditorInterface.get_editor_settings().get_setting("interface/editor/single_window_mode"):
			pop_pos += Vector2(get_window().position)
		popup_menu.popup(Rect2(pop_pos, popup_menu.size))


func _on_item_clicked(_idx, at_pos: Vector2, mouse_button_index: int) -> void:
	_on_empty_clicked(at_pos, mouse_button_index)


func _on_toolbar_menu_pressed(id: int) -> void:
	
	match( id ):
		0:
			# new file
			new_dialog.popup_file_dialog()
		1:
			# open file
			open_dialog.popup_file_dialog()
		2:
			# save file
			save_file()
		3:
			# save as
			if item_count > 0:
				save_as_dialog.popup_file_dialog()
		4:
			# close file
			close_file()
		5:
			# close all
			close_all()


func _on_popup_menu_pressed(id: int) -> void:
	match (id):
		0:
			# save
			save_file()
		1:
			# save as
			if item_count > 0:
				save_as_dialog.popup_file_dialog()
		2:
			# close
			close_file()
		3:
			# close all
			close_all()


func _on_file_selected(idx: int) -> void:
	# Switching tabs is navigation, not an edit, so it is not added to undo history.
	switch_file(idx)


func _on_data_modified(_a=0) -> void:
	set_modified(cur_idx, true)


func _on_confirm_dialog_action(action: String) -> void:
	confirm_dialog.hide()
	
	if deletion_queue.size() == 0:
		return
	var pending: Array = deletion_queue.duplicate()
	var close_everything := _close_all_pending
	deletion_queue.clear()
	_close_all_pending = false
	
	if action == 'save_file':
		for path in pending:
			var idx := index_of_path(path)
			if idx >= 0 and not save_file(idx):
				# Keep the tab open so the changes are not lost.
				return
	elif action != 'discard_file':
		return
	
	if close_everything:
		close_all(true)
	else:
		for path in pending:
			var idx := index_of_path(path)
			if idx >= 0:
				close_file(idx, true)


func _on_confirm_dialog_canceled() -> void:
	deletion_queue.clear()
	_close_all_pending = false


func _check_nest_targets(idx: int, save_path := '', report := false) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if idx < 0 or idx >= item_count:
		return issues
	var metadata: Dictionary = get_item_metadata(idx)
	var source_graph: GraphEdit = metadata['graph']
	var source_path: String = save_path if not save_path.is_empty() else metadata['path']
	var local_data: AriadneDialogueData = source_graph.get_data()
	var targets := {}
	for node in source_graph.get_children():
		if not node is GraphNode or not String(node.name).begins_with('6_'):
			continue
		var fields: Dictionary = node._to_dict(source_graph)
		var target_path := String(fields.get('file_path', '')).strip_edges()
		var target_id := String(fields.get('start_id', ''))
		var description := 'This dialogue' if target_path.is_empty() else target_path
		var target: AriadneDialogueData
		var message := ''
		if target_path.is_empty() or target_path == source_path:
			target = local_data
		elif targets.has(target_path):
			target = targets[target_path]
		else:
			for other_idx in item_count:
				var other: Dictionary = get_item_metadata(other_idx)
				if other['path'] == target_path:
					target = other['graph'].get_data()
					break
			if target == null and ResourceLoader.exists(target_path):
				target = ResourceLoader.load(target_path, '', ResourceLoader.CACHE_MODE_IGNORE) as AriadneDialogueData
			targets[target_path] = target
		if target_id.strip_edges().is_empty():
			message = 'Nest: Start ID is empty (%s)' % description
		elif target == null:
			message = 'Nest: dialogue cannot be loaded (%s), Start ID "%s"' % [description, target_id]
		elif not target.starts.has(target_id):
			message = 'Nest: Start ID "%s" does not exist in %s' % [target_id, description]
		elif not target.nodes.has(target.starts[target_id]):
			message = 'Nest: Start ID "%s" points to a missing node in %s' % [target_id, description]
		if not message.is_empty():
			issues.append({'node': String(node.name), 'message': message})
			if report:
				push_warning('%s | %s | %s' % [source_path, node.name, message])
	return issues
