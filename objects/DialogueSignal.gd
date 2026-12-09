@tool
class_name AriadneDialogueSignal
extends Resource

## Unique identifier emitted with this signal.
@export var identifier: String = '':
	set(value):
		identifier = value
		emit_changed()

## Named parameters emitted together as a dictionary. Leave empty for a single value.
@export var parameters: Array[AriadneDialogueSignalParameter] = []:
	set(value):
		parameters = value
		emit_changed()

## Type of the value emitted when Parameters is empty.
@export_enum('None:0', 'Boolean:1', 'Integer:2', 'Float:3', 'String:4') var value_type: int = TYPE_NIL:
	set(value):
		value_type = value
		emit_changed()
