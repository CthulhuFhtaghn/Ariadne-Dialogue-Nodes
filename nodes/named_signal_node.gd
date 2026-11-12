@tool
extends GraphNode

signal modified

@onready var signal_name_edit: LineEdit = $Body/SignalName
@onready var value_edit: LineEdit = $Body/Value

var undo_redo: EditorUndoRedoManager
var last_values := {'signal_name': '', 'value': ''}


func _to_dict(graph: GraphEdit) -> Dictionary:
	var connections: Array = graph.get_connections(name)
	return {
		'signal_name': signal_name_edit.text,
		'value': value_edit.text,
		'link': connections[0]['to_node'] if connections.size() > 0 else 'END'
	}


func _from_dict(dict: Dictionary) -> Array[String]:
	_set_field('signal_name', dict.get('signal_name', ''))
	_set_field('value', dict.get('value', ''))
	return [dict['link']]


func _set_field(field: String, text: String) -> void:
	var edit := signal_name_edit if field == 'signal_name' else value_edit
	edit.text = text
	last_values[field] = text


func _on_field_changed(_text: String, field: String) -> void:
	var timer: Timer = $NameTimer if field == 'signal_name' else $ValueTimer
	timer.start()


func _commit_field(field: String) -> void:
	var edit := signal_name_edit if field == 'signal_name' else value_edit
	var new_value := edit.text
	var old_value: String = last_values[field]
	if new_value == old_value:
		return
	if not undo_redo:
		_set_field(field, new_value)
		modified.emit()
		return
	undo_redo.create_action('Set signal ' + field)
	undo_redo.add_do_method(self, '_set_field', field, new_value)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_set_field', field, old_value)
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.commit_action()


func _on_modified() -> void:
	modified.emit()
