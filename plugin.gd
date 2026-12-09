@tool
extends EditorPlugin


const EditorScene := preload('res://addons/ariadne_dialogue_nodes/Editor.tscn')
const DialogueBoxScene := preload('res://addons/ariadne_dialogue_nodes/objects/DialogueBox.gd')
const DialogueBubbleScene := preload('res://addons/ariadne_dialogue_nodes/objects/DialogueBubble.gd')
const DialogueBoxIcon := preload('res://addons/ariadne_dialogue_nodes/icons/DialogueBox.svg')
const DialogueBubbleIcon := preload('res://addons/ariadne_dialogue_nodes/icons/DialogueBubble.svg')

const LAYOUT_SECTION := "AriadneDialogueNodes"
const AutoUpdate := preload('res://addons/ariadne_dialogue_nodes/auto_update.gd')
const CustomNodes := preload('res://addons/ariadne_dialogue_nodes/custom_nodes.gd')
# Before custom nodes were configurable, node types 13-15 were hard-coded to
# these paths. Projects that still have them get the same setup automatically.
const LEGACY_CUSTOM_SCENES := [
	'res://scenes/dialogue/get_character_data.tscn',
	'res://scenes/dialogue/activate_kink.tscn',
	'res://scenes/dialogue/party_action.tscn',
]
const LEGACY_CUSTOM_PROCESSORS := [
	'res://other/dialogue/get_character_data.gd',
	'res://other/dialogue/activate_kink.gd',
	'res://other/dialogue/party_action.gd',
]

var editor: Control
var _restoring_session := false
var _auto_update := AutoUpdate.new()


func _enter_tree() -> void:
	CustomNodes.register_settings()
	_migrate_legacy_custom_nodes()
	editor = EditorScene.instantiate()
	
	# add editor to main viewport
	get_editor_interface().get_editor_main_screen().add_child(editor)
	
	# get undo redo manager
	editor.undo_redo = get_undo_redo()
	editor.files.file_switched.connect(_on_dialogue_switched)
	editor.files.file_list_changed.connect(_on_dialogue_list_changed)
	
	_make_visible(false)
	
	# add dialogue box and bubble nodes
	add_custom_type(
		'AriadneDialogueBox',
		'Panel',
		DialogueBoxScene,
		DialogueBoxIcon)
	add_custom_type(
		'AriadneDialogueBubble',
		'RichTextLabel',
		DialogueBubbleScene,
		DialogueBubbleIcon
	)
	
	if ProjectSettings.get_setting(CustomNodes.AUTO_UPDATE_SETTING, true):
		_auto_update.start()
	
	print_debug('Plugin Enabled')


func _migrate_legacy_custom_nodes() -> void:
	if not CustomNodes.scene_paths().is_empty() or not CustomNodes.processor_paths().is_empty():
		return
	for path in LEGACY_CUSTOM_SCENES:
		if not ResourceLoader.exists(path):
			return
	ProjectSettings.set_setting(CustomNodes.SCENES_SETTING, PackedStringArray(LEGACY_CUSTOM_SCENES))
	ProjectSettings.set_setting(CustomNodes.PROCESSORS_SETTING, PackedStringArray(LEGACY_CUSTOM_PROCESSORS))
	ProjectSettings.save()
	print_rich('[color=yellow]Ariadne Dialogue Nodes: registered this project\'s custom nodes in Project Settings > Ariadne Dialogue Nodes > Custom Nodes.[/color]')


func _exit_tree() -> void:
	_auto_update.stop()
	
	# remove from main viewport
	if is_instance_valid(editor):
		editor.queue_free()
	
	remove_custom_type('AriadneDialogueBox')
	remove_custom_type('AriadneDialogueBubble')
	
	print_debug('Plugin Disabled')


func _has_main_screen() -> bool:
	return true


func _make_visible(visible) -> void:
	if is_instance_valid(editor):
		editor.visible = visible
		if visible:
			_show_dialogue_properties.call_deferred()


func _on_dialogue_switched() -> void:
	if not _restoring_session:
		queue_save_layout()
	if is_instance_valid(editor) and editor.visible:
		_show_dialogue_properties.call_deferred()


func _on_dialogue_list_changed() -> void:
	if not _restoring_session:
		queue_save_layout()
	if not is_instance_valid(editor) or editor.files.item_count != 0:
		return
	if EditorInterface.get_inspector().get_edited_object() is AriadneDialogueData:
		EditorInterface.inspect_object(null, "", true)


func _show_dialogue_properties() -> void:
	if not is_instance_valid(editor) or not editor.visible:
		return
	if editor.files.cur_idx < 0:
		return
	var metadata: Dictionary = editor.files.get_current_metadata()
	if not metadata.is_empty():
		EditorInterface.inspect_object(metadata['data'], "", true)


func _get_window_layout(configuration: ConfigFile) -> void:
	if _restoring_session or not is_instance_valid(editor):
		return
	var paths := PackedStringArray()
	for index in editor.files.item_count:
		var metadata: Dictionary = editor.files.get_item_metadata(index)
		paths.append(metadata.get('path', ''))
	var active_path := ''
	var selected: Dictionary = editor.files.get_current_metadata()
	if not selected.is_empty():
		active_path = selected.get('path', '')
	configuration.set_value(LAYOUT_SECTION, 'open_files', paths)
	configuration.set_value(LAYOUT_SECTION, 'active_file', active_path)


func _set_window_layout(configuration: ConfigFile) -> void:
	_restoring_session = true
	var saved_paths: Variant = configuration.get_value(LAYOUT_SECTION, 'open_files', PackedStringArray())
	var active_path: String = configuration.get_value(LAYOUT_SECTION, 'active_file', '')
	if not saved_paths is Array and not saved_paths is PackedStringArray:
		saved_paths = PackedStringArray()
	_restore_dialogue_session.call_deferred(saved_paths, active_path)


func _restore_dialogue_session(saved_paths: Variant, active_path: String) -> void:
	if not is_instance_valid(editor):
		return
	for path in saved_paths:
		if not path is String or path.is_empty():
			continue
		var already_open := false
		for index in editor.files.item_count:
			if editor.files.get_item_metadata(index).get('path', '') == path:
				already_open = true
				break
		if already_open:
			continue
		if not ResourceLoader.exists(path):
			push_warning("Cannot restore dialogue; file is missing: " + path)
			continue
		editor.files.open_file(path)
	for index in editor.files.item_count:
		if editor.files.get_item_metadata(index).get('path', '') == active_path:
			editor.files.switch_file(index)
			break
	_restoring_session = false
	queue_save_layout()


func _get_plugin_name() -> String:
	return 'Ariadne Dialogue'


func _get_plugin_icon() -> Texture2D:
	return preload('res://addons/ariadne_dialogue_nodes/icons/Dialogue.svg')


func _handles(object) -> bool:
	return object is AriadneDialogueData


func _edit(object) -> void:
	if object is AriadneDialogueData and is_instance_valid(editor):
		var current: Dictionary = editor.files.get_current_metadata()
		if not object.resource_path.is_empty() and (current.is_empty() or current.get('data') != object):
			editor.files.open_file(object.resource_path)


func _save_external_data() -> void:
	if is_instance_valid(editor):
		editor.files.save_all(true)
