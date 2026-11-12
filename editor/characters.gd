@tool
extends VBoxContainer

signal modified
signal characters_updated(character_list: Array[CelestCharacter])

@export var characters: Array[CelestCharacter] = []
@onready var inspector: EditorInspector = $Inspector
var _watched: Array[CelestCharacter] = []
var _loading := false

func _ready() -> void:
	inspector.property_edited.connect(_on_property_edited)
	inspector.edit(self)
	_watch_characters()

func _validate_property(property: Dictionary) -> void:
	if property.name != "characters":
		property.usage &= ~PROPERTY_USAGE_EDITOR

func get_data() -> Array[CelestCharacter]:
	return characters.duplicate()

func load_data(value: Array[CelestCharacter]) -> void:
	_loading = true
	characters = value.duplicate()
	_watch_characters()
	if is_node_ready():
		inspector.edit(null)
		inspector.edit(self)
	_loading = false
	characters_updated.emit(characters)

func _on_property_edited(property: String) -> void:
	if _loading or property != "characters":
		return
	_watch_characters()
	characters_updated.emit(characters)
	modified.emit()

func _watch_characters() -> void:
	for character in _watched:
		if is_instance_valid(character) and character.changed.is_connected(_on_character_changed):
			character.changed.disconnect(_on_character_changed)
	_watched.clear()
	for character in characters:
		if character and not _watched.has(character):
			_watched.append(character)
			character.changed.connect(_on_character_changed)

func _on_character_changed() -> void:
	if not _loading:
		characters_updated.emit(characters)
		modified.emit()
