@tool
extends GraphNode


signal modified
signal character_list_requested(dialogue_node: GraphNode)
signal disconnection_from_request(from_node: String, from_port: int)
signal connection_shift_request(from_node: String, old_port: int, new_port: int)

@export var resize_timer: Timer
@export var custom_speaker_timer: Timer
@export var dialogue_timer: Timer

@onready var speaker := %Speaker
@onready var custom_speaker := %CustomSpeaker
@onready var dialogue := %Dialogue
@onready var dialogue_panel := %DialoguePanel
@onready var dialogue_expanded := %DialogueExpanded

var undo_redo: EditorUndoRedoManager
var last_size := size
var last_custom_speaker := ''
var last_committed_speaker: AriadneCharacter
var cur_speaker_variable := ''
var last_committed_speaker_variable := ''
var character_variables: Array[String] = []
var cur_speaker: AriadneCharacter
var character_list: Array[AriadneCharacter] = []
var last_dialogue := ''
var base_color: Color = Color.WHITE


func _ready() -> void:
	if not resize_timer or not custom_speaker_timer or not dialogue_timer:
		push_error("Dialogue node requires resize, speaker and dialogue timers assigned in its scene.")
		return
	# Symbols are set from code so the scene file stays ASCII and cannot be
	# garbled by an editor that saves in a local code page.
	speaker.text = char(0x25BE)
	speaker.get_popup().id_pressed.connect(_on_speaker_selected)
	update_slots()
	reset_size()


func _to_dict(graph: GraphEdit) -> Dictionary:
	var dict := {}
	dict['speaker'] = {'character_variable': cur_speaker_variable} if not cur_speaker_variable.is_empty() else (cur_speaker if cur_speaker else custom_speaker.text)
	dict['dialogue'] = dialogue.text
	dict['size'] = size
	var connections: Array = graph.get_connections(name)
	dict['link'] = connections[0]['to_node'] if not connections.is_empty() else 'END'

	return dict


func _from_dict(dict: Dictionary) -> Array[String]:
	var next_nodes: Array[String] = []
	
	# set values
	if dict['speaker'] is Dictionary:
		set_speaker(null, '', str(dict['speaker'].get('character_variable', '')))
		_on_characters_updated(character_list)
	elif dict['speaker'] is AriadneCharacter:
		cur_speaker = dict['speaker']
		_on_characters_updated(character_list)
		set_speaker(cur_speaker)
	elif dict['speaker'] is String:
		set_speaker(null, dict['speaker'])

	dialogue.text = dict['dialogue']
	dialogue_expanded.text = dialogue.text
	last_dialogue = dialogue.text
	
	next_nodes.append(str(dict.get('link', 'END')))
	update_slots()

	# set size of node
	if dict.has('size'):
		var new_size: Vector2
		if dict['size'] is Vector2:
			new_size = dict['size']
		else: # for dialogue files created before v1.0.2
			new_size = Vector2( float(dict['size']['x']), float(dict['size']['y']) )
		size = new_size
		last_size = size
	
	return next_nodes


func set_dialogue_text(new_text: String) -> void:
	if dialogue.text != new_text:
		dialogue.text = new_text
	if dialogue_expanded.text != new_text:
		dialogue_expanded.text = dialogue.text
	last_dialogue = dialogue.text


func update_slots() -> void:
	clear_all_slots()
	set_slot($Body.get_index(), true, 0, base_color, true, 0, base_color)


func _on_resize(_new_size) -> void:
	resize_timer.stop()
	resize_timer.start()


func _on_resize_timer_timeout() -> void:
	if not undo_redo: return
	
	undo_redo.create_action('Set node size')
	undo_redo.add_do_method(self, 'set_size', size)
	undo_redo.add_do_property(self, 'last_size', size)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_property(self, 'last_size', last_size)
	undo_redo.add_undo_method(self, 'set_size', last_size)
	undo_redo.commit_action()


func _on_custom_speaker_changed(_new_text: String) -> void:
	if cur_speaker or not cur_speaker_variable.is_empty():
		return
	custom_speaker_timer.stop()
	custom_speaker_timer.start()


func _on_custom_speaker_timer_timeout() -> void:
	var new_text: String = custom_speaker.text
	if not undo_redo:
		set_speaker(null, new_text)
		_on_modified()
		return
	undo_redo.create_action('Set custom speaker')
	undo_redo.add_do_method(self, 'set_speaker', null, new_text)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, 'set_speaker', last_committed_speaker, last_custom_speaker, last_committed_speaker_variable)
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.commit_action()


func set_character_variables(names: Array[String]) -> void:
	character_variables = names.duplicate()
	_on_characters_updated(character_list)

func _on_characters_updated(updated: Array[AriadneCharacter]) -> void:
	character_list = updated.duplicate()
	if cur_speaker and not character_list.has(cur_speaker):
		character_list.append(cur_speaker)
	var popup: PopupMenu = speaker.get_popup()
	popup.clear()
	popup.add_radio_check_item('Custom character', 0)
	popup.set_item_metadata(0, {})
	var names := character_variables.duplicate()
	if not cur_speaker_variable.is_empty() and not names.has(cur_speaker_variable):
		names.append(cur_speaker_variable)
	for variable_name in names:
		if variable_name.is_empty():
			continue
		popup.add_radio_check_item(variable_name, popup.item_count)
		popup.set_item_metadata(popup.item_count - 1, {'character_variable': variable_name})
	for character in character_list:
		popup.add_radio_check_item(character.name if character else '(missing character)', popup.item_count)
		popup.set_item_metadata(popup.item_count - 1, {'character': character})
		if not character:
			popup.set_item_disabled(popup.item_count - 1, true)
	_update_speaker_selection()
	if cur_speaker:
		custom_speaker.text = cur_speaker.name
		last_custom_speaker = cur_speaker.name

func set_speaker(character: AriadneCharacter, custom_text: String = '', variable_name: String = '') -> void:
	custom_speaker_timer.stop()
	cur_speaker = character
	cur_speaker_variable = variable_name
	last_committed_speaker = character
	last_committed_speaker_variable = variable_name
	custom_speaker.text = variable_name if not variable_name.is_empty() else (character.name if character else custom_text)
	last_custom_speaker = custom_speaker.text
	custom_speaker.editable = character == null and variable_name.is_empty()
	_update_speaker_selection()

func _update_speaker_selection() -> void:
	var popup: PopupMenu = speaker.get_popup()
	for index in popup.item_count:
		var entry: Dictionary = popup.get_item_metadata(index)
		var checked := false
		if not cur_speaker_variable.is_empty():
			checked = entry.get('character_variable', '') == cur_speaker_variable
		elif cur_speaker:
			checked = entry.get('character') == cur_speaker
		else:
			checked = index == 0
		popup.set_item_checked(index, checked)

func _on_speaker_selected(idx: int) -> void:
	if not custom_speaker_timer.is_stopped():
		_on_custom_speaker_timer_timeout()
	var entry: Dictionary = speaker.get_popup().get_item_metadata(idx)
	var character: AriadneCharacter = entry.get('character')
	var variable_name: String = entry.get('character_variable', '')
	if not undo_redo:
		set_speaker(character, '', variable_name)
		modified.emit()
		return
	undo_redo.create_action('Set speaker')
	undo_redo.add_do_method(self, 'set_speaker', character, '', variable_name)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, 'set_speaker', cur_speaker, custom_speaker.text, cur_speaker_variable)
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.commit_action()


func _on_dialogue_text_changed() -> void:
	dialogue_timer.stop()
	dialogue_timer.start()


func _on_dialogue_timer_timeout() -> void:
	if not undo_redo: return
	
	undo_redo.create_action('Set dialogue text')
	if dialogue_panel.visible:
		undo_redo.add_do_method(self, 'set_dialogue_text', dialogue_expanded.text)
	else:
		undo_redo.add_do_method(self, 'set_dialogue_text', dialogue.text)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_method(dialogue_expanded, 'release_focus')
	undo_redo.add_undo_method(self, 'set_dialogue_text', last_dialogue)
	undo_redo.commit_action()


func _on_expand_button_pressed() -> void:
	dialogue_panel.popup_centered()
	dialogue_expanded.grab_focus()


func _on_close_button_pressed() -> void:
	dialogue_panel.hide()


func _on_modified() -> void:
	modified.emit()
