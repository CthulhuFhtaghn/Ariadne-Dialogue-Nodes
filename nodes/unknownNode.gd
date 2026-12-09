@tool
extends GraphNode
## Stand-in for a node type that this project does not define (for example a
## custom node whose scene is not configured). Keeps the saved fields unchanged
## so saving the dialogue does not lose the node.

signal modified

var undo_redo: EditorUndoRedoManager
var _fields := {}


func _to_dict(_graph: GraphEdit) -> Dictionary:
	var dict := _fields.duplicate(true)
	dict.erase('offset')
	return dict


func _from_dict(dict: Dictionary) -> Array[String]:
	_fields = dict.duplicate(true)
	var type := String(name).get_slice('_', 0)
	title = 'Unknown node %s' % type
	$Info.text = 'Node type %s is not configured.\nSet it in Project Settings >\nAriadne Dialogue Nodes > Custom Nodes.\nIts data is kept when saving.' % type
	return []
