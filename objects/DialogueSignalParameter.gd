@tool
class_name AriadneDialogueSignalParameter
extends Resource

@export var name: String = '':
	set(value):
		name = value
		emit_changed()

@export_enum('Boolean:1', 'Integer:2', 'Float:3', 'String:4') var value_type: int = TYPE_STRING:
	set(value):
		value_type = value
		emit_changed()
