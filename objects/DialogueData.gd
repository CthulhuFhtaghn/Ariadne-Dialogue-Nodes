@tool
## Data for processing dialogue through a [param AriadneDialogueParser].
@icon('res://addons/ariadne_dialogue_nodes/icons/Dialogue.svg')
class_name AriadneDialogueData
extends Resource

## Contains the start IDs as keys and their respective node name as values.
## Example: { "START": "0_1" }
@export_storage var starts: Dictionary = {}
## Contains all the data for each node in a dialogue graph with their node names as keys.[br]
## Dialogue nodes (1_) store a single link; answers/options belong only to Response nodes (10_).
## Example: [code]{ "0_1": { "link": "1_1", "offset": Vector2(0, 0), "start_id": "START" } }[/code]
@export_storage var nodes: Dictionary = {}
## Contains the variable data including the variable name, data type and initial value.[br]
## Example: [code]{ "COINS": { "type": TYPE_INT, "value": 10 } }[/code]
@export_storage var variables: Dictionary = {}
## Contains the node names of all the nodes not connected to a dialogue tree
@export_storage var strays: Array[String] = []
## Characters available to this dialogue.
@export var characters: Array[AriadneCharacter] = []
@export var character_variables: Array[String] = []
## Signals that can be emitted by this dialogue.
@export var registered_signals: Array[AriadneDialogueSignal] = []
