@tool
extends GraphNode

signal modified

var undo_redo: EditorUndoRedoManager
var weights: Array[float] = []
var rows: Array[HBoxContainer] = []
var output_names: Array[String] = []
var created_outputs: Array[bool] = []
@onready var add_button: Button = $AddOutput

func _ready() -> void:
	add_button.pressed.connect(_on_add_output)
	_append_output()

func _append_output(weight := 1.0, output_name := '', created := false) -> void:
	var index := rows.size()
	var row := HBoxContainer.new()
	var label := LineEdit.new()
	label.placeholder_text = 'Output %d' % (index + 1)
	label.text = output_name
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var field := SpinBox.new()
	field.min_value = 0.0
	field.max_value = 1000000.0
	field.allow_greater = true
	field.step = 0.1
	field.value = weight
	field.tooltip_text = 'Weight (0 disables this output)'
	row.add_child(field)
	add_child(row)
	move_child(row, add_button.get_index())
	rows.append(row)
	weights.append(weight)
	output_names.append(output_name)
	created_outputs.append(created)
	label.text_changed.connect(_on_name_changed.bind(index))
	_set_created(index, created)
	field.value_changed.connect(_on_weight_changed.bind(index))
	_update_slots()

func _update_slots() -> void:
	clear_all_slots()
	set_slot(0, true, 0, Color.WHITE, false, 0, Color.WHITE)
	for row in rows:
		set_slot(row.get_index(), false, 0, Color.WHITE, true, 0, Color.WHITE)
	reset_size()

func _set_created(index: int, created: bool) -> void:
	created_outputs[index] = created
	for control in rows[index].get_children():
		control.visible = created
	rows[index].custom_minimum_size.y = 0.0 if created else 24.0

func ensure_spare_output(graph: GraphEdit) -> void:
	var layout_changed := false
	for index in rows.size():
		if not created_outputs[index] and not graph.get_connections(name, index).is_empty():
			_set_created(index, true)
			layout_changed = true
	if not rows.is_empty() and created_outputs[-1]:
		_append_output()
	if layout_changed:
		reset_size()

func _set_name(index: int, output_name: String) -> void:
	output_names[index] = output_name
	var field: LineEdit = rows[index].get_child(0)
	if field.text != output_name:
		field.text = output_name
	modified.emit()

func _on_name_changed(output_name: String, index: int) -> void:
	if not undo_redo:
		_set_name(index, output_name)
		return
	undo_redo.create_action('Set random output %d name' % (index + 1), UndoRedo.MERGE_ENDS, self)
	undo_redo.add_do_method(self, '_set_name', index, output_name)
	undo_redo.add_undo_method(self, '_set_name', index, output_names[index])
	undo_redo.commit_action()

func _set_weight(index: int, weight: float) -> void:
	weights[index] = weight
	var field: SpinBox = rows[index].get_child(1)
	field.set_value_no_signal(weight)
	modified.emit()

func _on_weight_changed(weight: float, index: int) -> void:
	if not is_finite(weight) or weight < 0.0:
		_set_weight(index, weights[index])
		return
	if not undo_redo:
		_set_weight(index, weight)
		return
	undo_redo.create_action('Set random output weight')
	undo_redo.add_do_method(self, '_set_weight', index, weight)
	undo_redo.add_undo_method(self, '_set_weight', index, weights[index])
	undo_redo.commit_action()

func _truncate_outputs(count: int, notify := true) -> void:
	while rows.size() > count:
		var row: HBoxContainer = rows.pop_back()
		weights.pop_back()
		output_names.pop_back()
		created_outputs.pop_back()
		remove_child(row)
		row.queue_free()
	_update_slots()
	if notify:
		modified.emit()

func _add_output() -> void:
	_set_created(rows.size() - 1, true)
	_append_output()
	modified.emit()

func _undo_add_output(count: int) -> void:
	_truncate_outputs(count, false)
	_set_created(count - 1, false)
	reset_size()
	modified.emit()

func _on_add_output() -> void:
	if not undo_redo:
		_add_output()
		return
	undo_redo.create_action('Add random output')
	undo_redo.add_do_method(self, '_add_output')
	undo_redo.add_undo_method(self, '_undo_add_output', rows.size())
	undo_redo.commit_action()

func _to_dict(graph: GraphEdit) -> Dictionary:
	var links := {}
	for connection in graph.get_connections(name):
		links[connection.from_port] = connection.to_node
	var outputs: Array[Dictionary] = []
	for index in rows.size():
		outputs.append({'name': output_names[index], 'weight': weights[index], 'link': links.get(index, 'END'), 'created': created_outputs[index]})
	return {'outputs': outputs}

func _from_dict(dict: Dictionary) -> Array[String]:
	_truncate_outputs(0, false)
	var links: Array[String] = []
	var outputs: Array = dict.get('outputs', [])
	for index in outputs.size():
		var output: Dictionary = outputs[index]
		var weight := float(output.get('weight', 1.0))
		var output_name := str(output.get('name', ''))
		var created: bool = output.get('created', index < outputs.size() - 1 or output.get('link', 'END') != 'END' or weight != 1.0 or not output_name.is_empty())
		_append_output(weight if is_finite(weight) and weight >= 0.0 else 0.0, output_name, created)
		links.append(str(output.get('link', 'END')))
	if rows.is_empty() or created_outputs[-1]:
		_append_output()
	return links
