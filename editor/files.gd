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

const VariablesScene := preload('res://addons/celest_dialogue_nodes/editor/Variables.tscn')
const GraphScene := preload('res://addons/celest_dialogue_nodes/editor/Graph.tscn')

var file_icon := preload('res://addons/celest_dialogue_nodes/icons/Script.svg')
var cur_idx := -1
var deletion_queue := []
var _watched_resources: Array[Resource] = []


func _ready() -> void:
	confirm_dialog.get_ok_button().hide()
	confirm_dialog.add_button('Save', true, 'save_file')
	confirm_dialog.add_button('Discard', true, 'discard_file')
	confirm_dialog.add_cancel_button('Cancel')
	
	if Engine.is_editor_hint():
		EditorInterface.get_inspector().property_edited.connect(_on_inspector_property_edited)


func _exit_tree() -> void:
	_unwatch_resources()
	if Engine.is_editor_hint():
		var inspector := EditorInterface.get_inspector()
		if inspector.property_edited.is_connected(_on_inspector_property_edited):
			inspector.property_edited.disconnect(_on_inspector_property_edited)


func create_entry(file_name: String, path: String, data: CelestDialogueData) -> void:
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
			'modified': false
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
	var data := CelestDialogueData.new()
	
	# save dialogue data to file
	ResourceSaver.save(data, path)
	# create entry for file
	create_entry(file_name, path, data)
	
	if editor._debug:
		print('File created: ', path)


func open_file(path: String) -> void:
	var file_name: String = path.split('/')[-1]
	var data := ResourceLoader.load(path, '', ResourceLoader.CACHE_MODE_IGNORE)
	if not data is CelestDialogueData:
		printerr('File is not supported!')
		return
	
	# create entry for file
	create_entry(file_name, path, data)
	
	if editor._debug:
		print('File opened: ', path)


func save_file(idx := cur_idx) -> void:
	if idx < 0: return
	
	var metadata := get_item_metadata(idx)
	
	var data: CelestDialogueData = metadata['data']
	var graph_data: CelestDialogueData = metadata['graph'].get_data()
	data.starts = graph_data.starts
	data.nodes = graph_data.nodes
	data.strays = graph_data.strays
	data.variables = metadata['variables'].get_data()
	
	# save to file
	ResourceSaver.save(data, metadata['path'])
	set_item_metadata(idx, metadata)
	
	# toggle modified flag
	set_modified(idx, false)
	
	if editor._debug:
		print('File saved: ', metadata['path'])


func save_as(path: String) -> void:
	var file_name: String = path.split('/')[-1]
	var metadata := get_item_metadata(cur_idx)
	
	var data: CelestDialogueData = metadata['graph'].get_data()
	data.characters = metadata['data'].characters.duplicate()
	data.registered_signals = metadata['data'].registered_signals.duplicate()
	data.variables = metadata['variables'].get_data()
	# save dialogue data to file
	ResourceSaver.save(data, path)
	# create entry for file
	create_entry(file_name, path, data)
	
	if editor._debug:
		print('File saved as: ', path)


func save_all() -> void:
	for idx in range(item_count):
		save_file(idx)


func close_file(idx := cur_idx) -> void:
	if item_count == 0: return
	
	idx = wrapi(idx, 0, item_count)
	var metadata := get_item_metadata(idx)
	var closed_before_current := cur_idx >= 0 and idx < cur_idx

	if metadata['modified'] and not idx in deletion_queue:
		deletion_queue.append(idx)
		confirm_dialog.popup_centered()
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


func close_all() -> void:
	# check any modified files
	deletion_queue.clear()
	for idx in range(item_count):
		if get_item_metadata(idx)['modified']:
			deletion_queue.append(idx)
	if deletion_queue.size() > 0:
		confirm_dialog.popup_centered()
		return
	
	# delete if none are modified
	_unwatch_resources()
	cur_idx = -1 
	for idx in range(item_count):
		close_file(0)


func switch_file(idx: int, ensure_path := '') -> void:
	if item_count == 0 or idx > item_count:
		return
	
	idx = wrapi(idx, 0, item_count)
	var new_metadata := get_item_metadata(idx)
	
	# ensure the path is the same
	if ensure_path != '' and new_metadata['path'] != ensure_path:
		return
	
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
		if is_instance_valid(resource) and resource.changed.is_connected(_on_dialogue_resource_changed):
			resource.changed.disconnect(_on_dialogue_resource_changed)
	_watched_resources.clear()


func _refresh_dialogue_properties(mark_modified := true) -> void:
	if cur_idx < 0 or cur_idx >= item_count:
		return
	var metadata := get_item_metadata(cur_idx)
	var data: CelestDialogueData = metadata['data']
	_unwatch_resources()
	var resources: Array[Resource] = [data]
	for character in data.characters:
		if character and not resources.has(character):
			resources.append(character)
	for definition in data.registered_signals:
		if definition and not resources.has(definition):
			resources.append(definition)
	for resource in resources:
		resource.changed.connect(_on_dialogue_resource_changed)
	_watched_resources = resources
	metadata['graph']._on_characters_updated(data.characters)
	metadata['graph']._on_signals_updated(data.registered_signals)
	if mark_modified:
		_on_data_modified()


func _on_dialogue_resource_changed() -> void:
	_refresh_dialogue_properties()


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
	if not editor.undo_redo:
		switch_file(idx)
		return
	
	var cur_metadata := get_item_metadata(cur_idx)
	var new_metadata := get_item_metadata(idx)
	
	editor.undo_redo.create_action('Switch file')
	editor.undo_redo.add_do_method(self, 'switch_file', idx, new_metadata['path'])
	editor.undo_redo.add_undo_method(self, 'switch_file', cur_idx, cur_metadata['path'])
	editor.undo_redo.commit_action()


func _on_data_modified(_a=0) -> void:
	set_modified(cur_idx, true)


func _on_confirm_dialog_action(action: String) -> void:
	confirm_dialog.hide()
	
	if deletion_queue.size() == 0:
		return
	
	match (action):
		'save_file':
			for idx in deletion_queue:
				save_file(idx)
			close_all()
				#await get_tree().idle_frame
		'discard_file':
			for idx in range(item_count):
				close_file(-1)
	deletion_queue.clear()


func _on_confirm_dialog_canceled() -> void:
	deletion_queue.clear()
