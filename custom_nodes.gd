@tool
extends RefCounted
## Project-specific dialogue nodes.
##
## The addon ships built-in node types 0-12. A game can add its own node types
## in Project Settings > Ariadne Dialogue Nodes > Custom Nodes:
## - [code]scenes[/code]: editor GraphNode scenes. Entry [code]i[/code] becomes
##   node type [code]FIRST_ID + i[/code] (node names like [code]13_1[/code]).
## - [code]processors[/code]: scripts with [code]process(parser, fields)[/code]
##   that run the node during gameplay, in the same order as the scenes.
## Keep the order stable: saved dialogues store the node type number.

const FIRST_ID := 13
const SCENES_SETTING := "ariadne_dialogue_nodes/custom_nodes/scenes"
const PROCESSORS_SETTING := "ariadne_dialogue_nodes/custom_nodes/processors"
const AUTO_UPDATE_SETTING := "ariadne_dialogue_nodes/auto_update/enabled"

const UnknownNodeScene := preload("res://addons/ariadne_dialogue_nodes/nodes/UnknownNode.tscn")


static func scene_paths() -> PackedStringArray:
	return PackedStringArray(ProjectSettings.get_setting(SCENES_SETTING, PackedStringArray()))


static func processor_paths() -> PackedStringArray:
	return PackedStringArray(ProjectSettings.get_setting(PROCESSORS_SETTING, PackedStringArray()))


## Returns the custom scene for [param id], or null when it is not configured or missing.
static func scene(id: int) -> PackedScene:
	var paths := scene_paths()
	var index := id - FIRST_ID
	if index < 0 or index >= paths.size() or paths[index].strip_edges().is_empty():
		return null
	var path := paths[index].strip_edges()
	if not ResourceLoader.exists(path):
		push_warning("Ariadne Dialogue: custom node %d scene is missing: %s" % [id, path])
		return null
	return load(path) as PackedScene


## Returns the gameplay processor script for [param id], or null when it is not configured or missing.
## The parser calls its static [code]process(parser, fields)[/code].
static func processor(id: int) -> Object:
	var paths := processor_paths()
	var index := id - FIRST_ID
	if index < 0 or index >= paths.size() or paths[index].strip_edges().is_empty():
		return null
	var path := paths[index].strip_edges()
	if not ResourceLoader.exists(path):
		push_error("Ariadne Dialogue: custom node %d processor is missing: %s" % [id, path])
		return null
	return load(path)


static func register_settings() -> void:
	_add_setting(SCENES_SETTING, PackedStringArray(), TYPE_PACKED_STRING_ARRAY,
			PROPERTY_HINT_TYPE_STRING, "%d/%d:*.tscn,*.scn" % [TYPE_STRING, PROPERTY_HINT_FILE])
	_add_setting(PROCESSORS_SETTING, PackedStringArray(), TYPE_PACKED_STRING_ARRAY,
			PROPERTY_HINT_TYPE_STRING, "%d/%d:*.gd" % [TYPE_STRING, PROPERTY_HINT_FILE])
	_add_setting(AUTO_UPDATE_SETTING, true, TYPE_BOOL)


static func _add_setting(setting: String, default: Variant, type: int, hint := PROPERTY_HINT_NONE, hint_string := "") -> void:
	if not ProjectSettings.has_setting(setting):
		ProjectSettings.set_setting(setting, default)
	ProjectSettings.set_initial_value(setting, default)
	ProjectSettings.add_property_info({"name": setting, "type": type, "hint": hint, "hint_string": hint_string})
	ProjectSettings.set_as_basic(setting, true)
