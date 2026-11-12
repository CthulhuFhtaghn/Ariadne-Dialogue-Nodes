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
	if Engine.is_editor_hint():
		EditorInterface.get_inspector().property_edited.connect(_on_main_inspector_property_edited)
	inspector.edit(self)
	_watch_characters()

func _exit_tree() -> void:
	if Engine.is_editor_hint():
		var main_inspector := EditorInterface.get_inspector()
		if main_inspector.property_edited.is_connected(_on_main_inspector_property_edited):
			main_inspector.property_edited.disconnect(_on_main_inspector_property_edited)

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
		if Engine.is_editor_hint() and EditorInterface.get_inspector().get_edited_object() == self:
			EditorInterface.get_inspector().edit(self)
	_loading = false
	characters_updated.emit(characters)

func _on_property_edited(property: String) -> void:
	if _loading or property != "characters":
		return
	_watch_characters()
	characters_updated.emit(characters)
	modified.emit()

func _on_main_inspector_property_edited(property: String) -> void:
	if EditorInterface.get_inspector().get_edited_object() != self:
		return
	_on_property_edited(property)
	if property == "characters":
		inspector.edit(null)
		inspector.edit(self)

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
