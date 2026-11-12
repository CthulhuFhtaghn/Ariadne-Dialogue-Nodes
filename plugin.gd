@tool
extends EditorPlugin


const EditorScene := preload('res://addons/celest_dialogue_nodes/Editor.tscn')
const DialogueBoxScene := preload('res://addons/celest_dialogue_nodes/objects/DialogueBox.gd')
const DialogueBubbleScene := preload('res://addons/celest_dialogue_nodes/objects/DialogueBubble.gd')
const DialogueBoxIcon := preload('res://addons/celest_dialogue_nodes/icons/DialogueBox.svg')
const DialogueBubbleIcon := preload('res://addons/celest_dialogue_nodes/icons/DialogueBubble.svg')

var editor: Control


func _enter_tree() -> void:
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
		'CelestDialogueBox',
		'Panel',
		DialogueBoxScene,
		DialogueBoxIcon)
	add_custom_type(
		'CelestDialogueBubble',
		'RichTextLabel',
		DialogueBubbleScene,
		DialogueBubbleIcon
	)
	
	print_debug('Plugin Enabled')


func _exit_tree() -> void:
	# remove from main viewport
	if is_instance_valid(editor):
		editor.queue_free()
	
	remove_custom_type('CelestDialogueBox')
	remove_custom_type('CelestDialogueBubble')
	
	print_debug('Plugin Disabled')


func _has_main_screen() -> bool:
	return true


func _make_visible(visible) -> void:
	if is_instance_valid(editor):
		editor.visible = visible
		if visible:
			_show_dialogue_properties.call_deferred()


func _on_dialogue_switched() -> void:
	if is_instance_valid(editor) and editor.visible:
		_show_dialogue_properties.call_deferred()


func _on_dialogue_list_changed() -> void:
	if not is_instance_valid(editor) or editor.files.item_count != 0:
		return
	if EditorInterface.get_inspector().get_edited_object() == editor.characters:
		EditorInterface.inspect_object(null, "", true)


func _show_dialogue_properties() -> void:
	if not is_instance_valid(editor) or not editor.visible:
		return
	if editor.files.cur_idx < 0:
		return
	EditorInterface.inspect_object(editor.characters, "", true)


func _get_plugin_name() -> String:
	return 'Celest Dialogue'


func _get_plugin_icon() -> Texture2D:
	return preload('res://addons/celest_dialogue_nodes/icons/Dialogue.svg')


func _handles(object) -> bool:
	return object is CelestDialogueData


func _edit(object) -> void:
	if object is CelestDialogueData and is_instance_valid(editor):
		editor.files.open_file(object.resource_path)


func _save_external_data() -> void:
	if is_instance_valid(editor):
		editor.files.save_all()
