@tool
extends VBoxContainer

signal modified
signal characters_updated(character_list: Array[CelestCharacter])

@export var editor_path: NodePath
@onready var list: ItemList = $CharacterItems
@onready var open_dialog: FileDialog = $OpenDialog
var characters: Array[CelestCharacter] = []

func get_data() -> Array[CelestCharacter]:
	return characters.duplicate()

func load_data(value: Array[CelestCharacter]) -> void:
	characters = value.duplicate()
	list.clear()
	for character in characters:
		list.add_item(character.name if character else "(missing character)")
	characters_updated.emit(characters)

func _on_load_button_pressed() -> void:
	open_dialog.popup_centered()

func _on_files_selected(paths: PackedStringArray) -> void:
	var updated := characters.duplicate()
	for path in paths:
		var character = load(path)
		if character is CelestCharacter and not updated.has(character):
			updated.append(character)
		elif not character is CelestCharacter:
			printerr("Not a CelestCharacter resource: ", path)
	_apply_change(updated)

func _on_remove_pressed() -> void:
	var updated := characters.duplicate()
	var selected := list.get_selected_items()
	for i in range(selected.size() - 1, -1, -1):
		updated.remove_at(selected[i])
	_apply_change(updated)

func _apply_change(updated: Array[CelestCharacter]) -> void:
	var editor := get_node_or_null(editor_path)
	if not editor or not editor.undo_redo:
		load_data(updated)
		modified.emit()
		return
	editor.undo_redo.create_action("Edit characters")
	editor.undo_redo.add_do_method(self, "load_data", updated)
	editor.undo_redo.add_do_method(self, "emit_signal", "modified")
	editor.undo_redo.add_undo_method(self, "load_data", characters.duplicate())
	editor.undo_redo.add_undo_method(self, "emit_signal", "modified")
	editor.undo_redo.commit_action()
