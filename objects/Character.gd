@tool
@icon('res://addons/ariadne_dialogue_nodes/icons/Character.svg')
## The data for a speaker in a dialogue.
class_name AriadneCharacter
extends Resource

@export var name: String = '':
	set(value):
		name = value
		emit_changed()
@export var image: Texture2D:
	set(value):
		image = value
		emit_changed()
@export var color: Color = Color.WHITE:
	set(value):
		color = value
		emit_changed()
