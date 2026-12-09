@tool
extends 'res://addons/ariadne_dialogue_nodes/nodes/dialogueNode.gd'

var variable_name := ''
@onready var variable_selector: OptionButton = $Variable/Selector

func update_slots() -> void:
	# The extra variable selector shifts Body away from the inherited slot 0.
	clear_all_slots()
	super.update_slots()

func _ready() -> void:
	super._ready()
	$Body/DialogueLabel.hide()
	$Body/DialogueContainer.hide()
	variable_selector.item_selected.connect(_on_variable_selected)
	_refresh_variables()
	reset_size()

func set_character_variables(names: Array[String]) -> void:
	super.set_character_variables(names)
	_refresh_variables()

func _refresh_variables() -> void:
	if not is_node_ready():
		return
	variable_selector.clear()
	variable_selector.add_item('Select character variable')
	variable_selector.set_item_metadata(0, '')
	var names := character_variables.duplicate()
	if not variable_name.is_empty() and not names.has(variable_name):
		names.append(variable_name)
	for item in names:
		if item.is_empty():
			continue
		variable_selector.add_item(item)
		variable_selector.set_item_metadata(variable_selector.item_count - 1, item)
		if item == variable_name:
			variable_selector.select(variable_selector.item_count - 1)

func _set_variable(value: String) -> void:
	variable_name = value
	_refresh_variables()
	modified.emit()

func _on_variable_selected(index: int) -> void:
	var value: String = variable_selector.get_item_metadata(index)
	if not undo_redo:
		_set_variable(value)
		return
	undo_redo.create_action('Set character variable target')
	undo_redo.add_do_method(self, '_set_variable', value)
	undo_redo.add_undo_method(self, '_set_variable', variable_name)
	undo_redo.commit_action()

func _to_dict(graph: GraphEdit) -> Dictionary:
	var fields: Dictionary = super._to_dict(graph)
	var connections: Array = graph.get_connections(name)
	return {'variable': variable_name, 'speaker': fields.speaker,
		'link': connections[0].to_node if not connections.is_empty() else 'END'}

func _from_dict(fields: Dictionary) -> Array[String]:
	variable_name = str(fields.get('variable', ''))
	super._from_dict({'speaker': fields.get('speaker', ''), 'dialogue': '',
		'link': fields.get('link', 'END')})
	_refresh_variables()
	return [str(fields.get('link', 'END'))]
