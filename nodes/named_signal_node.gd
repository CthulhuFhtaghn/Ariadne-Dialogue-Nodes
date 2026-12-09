@tool
extends GraphNode

signal modified

@onready var selector: OptionButton = $Body/Signal
@onready var boolean_value: CheckBox = $Body/BooleanValue
@onready var number_value: SpinBox = $Body/NumberValue
@onready var string_value: LineEdit = $Body/StringValue

var undo_redo: EditorUndoRedoManager
var definitions: Array[AriadneDialogueSignal] = []
var signal_id := ''
var value: Variant = null
var legacy := false
var _updating := false
var _parameter_schema := ''
var _parameter_fields: Dictionary = {}
var _parameter_box: VBoxContainer

func _ready() -> void:
	_refresh_controls()

func set_registered_signals(new_definitions: Array[AriadneDialogueSignal]) -> void:
	definitions = new_definitions.duplicate()
	if is_node_ready():
		_refresh_controls()

func _definition() -> AriadneDialogueSignal:
	for definition in definitions:
		if definition and definition.identifier == signal_id and not signal_id.is_empty():
			return definition
	return null

func _default_value(type: int) -> Variant:
	match type:
		TYPE_BOOL: return false
		TYPE_INT: return 0
		TYPE_FLOAT: return 0.0
		TYPE_STRING: return ''
	return null

func _refresh_controls() -> void:
	_updating = true
	selector.clear()
	selector.add_item('Select signal')
	selector.set_item_metadata(0, '')
	var selected := 0
	for definition in definitions:
		if not definition or definition.identifier.is_empty():
			continue
		selector.add_item(definition.identifier)
		var index := selector.item_count - 1
		selector.set_item_metadata(index, definition.identifier)
		if definition.identifier == signal_id:
			selected = index
	if not signal_id.is_empty() and selected == 0:
		selector.add_item(signal_id + ' (missing)')
		selected = selector.item_count - 1
		selector.set_item_metadata(selected, signal_id)
	selector.select(selected)
	var definition := _definition()
	var multiple := definition != null and not definition.parameters.is_empty()
	var type: int = definition.value_type if definition and not multiple else TYPE_NIL
	boolean_value.visible = type == TYPE_BOOL
	number_value.visible = type == TYPE_INT or type == TYPE_FLOAT
	string_value.visible = type == TYPE_STRING
	if definition and not multiple and typeof(value) != type:
		value = _default_value(type)
	boolean_value.button_pressed = bool(value) if type == TYPE_BOOL else false
	number_value.step = 1.0 if type == TYPE_INT else 0.01
	if type == TYPE_INT or type == TYPE_FLOAT:
		number_value.value = float(value)
	var text := str(value) if type == TYPE_STRING else ''
	if string_value.text != text:
		string_value.text = text
	_refresh_parameters(definition if multiple else null)
	_updating = false
	reset_size()

func _to_dict(graph: GraphEdit) -> Dictionary:
	var connections: Array = graph.get_connections(name)
	var link: String = connections[0].to_node if not connections.is_empty() else 'END'
	if legacy:
		return {'signalValue': value, 'link': link}
	var payload: Variant = value
	var definition := _definition()
	if definition and not definition.parameters.is_empty():
		payload = {}
		for parameter in definition.parameters:
			if parameter and not parameter.name.is_empty():
				payload[parameter.name] = value.get(parameter.name, _default_value(parameter.value_type))
	return {'signal_name': signal_id, 'value': payload, 'link': link}

func _from_dict(dict: Dictionary) -> Array[String]:
	legacy = dict.has('signalValue')
	signal_id = dict.get('signal_name', '')
	value = dict.get('signalValue', '') if legacy else dict.get('value')
	_refresh_controls()
	return [dict.get('link', 'END')]

func _set_state(new_id: String, new_value: Variant, is_legacy: bool) -> void:
	signal_id = new_id
	value = new_value.duplicate(true) if new_value is Dictionary else new_value
	legacy = is_legacy
	_refresh_controls()

func _commit(new_id: String, new_value: Variant, is_legacy := false) -> void:
	if _updating or (signal_id == new_id and value == new_value and legacy == is_legacy):
		return
	if not undo_redo:
		_set_state(new_id, new_value, is_legacy)
		modified.emit()
		return
	undo_redo.create_action('Set dialogue signal')
	undo_redo.add_do_method(self, '_set_state', new_id, new_value, is_legacy)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_set_state', signal_id, value, legacy)
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.commit_action()

func _on_signal_selected(index: int) -> void:
	if _updating: return
	var new_id: String = selector.get_item_metadata(index)
	var type := TYPE_NIL
	for definition in definitions:
		if definition and definition.identifier == new_id:
			type = definition.value_type
			break
	_commit(new_id, _default_value(type))

func _on_boolean_changed(new_value: bool) -> void:
	_commit(signal_id, new_value)

func _on_number_changed(new_value: float) -> void:
	var definition := _definition()
	if definition:
		_commit(signal_id, int(new_value) if definition.value_type == TYPE_INT else new_value)

func _on_string_changed(new_value: String) -> void:
	_commit(signal_id, new_value)

func _on_modified() -> void:
	modified.emit()


func _refresh_parameters(definition: AriadneDialogueSignal) -> void:
	var schema: Array = []
	if definition:
		for parameter in definition.parameters:
			if parameter and not parameter.name.is_empty():
				schema.append([parameter.name, parameter.value_type])
	var signature := var_to_str(schema)
	if _parameter_box == null:
		_parameter_box = VBoxContainer.new()
		$Body.add_child(_parameter_box)
	if signature != _parameter_schema:
		_parameter_schema = signature
		_parameter_fields.clear()
		for child in _parameter_box.get_children():
			_parameter_box.remove_child(child)
			child.queue_free()
		for entry in schema:
			var row := HBoxContainer.new()
			var label := Label.new()
			label.text = entry[0]
			row.add_child(label)
			var field: Control
			match int(entry[1]):
				TYPE_BOOL:
					var toggle := CheckBox.new()
					toggle.toggled.connect(_on_parameter_changed.bind(entry[0], TYPE_BOOL))
					field = toggle
				TYPE_INT, TYPE_FLOAT:
					var number := SpinBox.new()
					number.allow_greater = true
					number.allow_lesser = true
					number.step = 1.0 if int(entry[1]) == TYPE_INT else 0.01
					number.value_changed.connect(_on_parameter_changed.bind(entry[0], int(entry[1])))
					field = number
				_:
					var text := LineEdit.new()
					text.text_changed.connect(_on_parameter_changed.bind(entry[0], TYPE_STRING))
					field = text
			field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(field)
			_parameter_box.add_child(row)
			_parameter_fields[entry[0]] = field
	_parameter_box.visible = not schema.is_empty()
	if not definition:
		return
	var values: Dictionary = value.duplicate(true) if value is Dictionary else {}
	for index in schema.size():
		var entry: Array = schema[index]
		var key: String = entry[0]
		var type: int = entry[1]
		if not values.has(key) or typeof(values[key]) != type:
			values[key] = value if index == 0 and typeof(value) == type else _default_value(type)
		var field: Control = _parameter_fields[key]
		if field is CheckBox:
			field.set_pressed_no_signal(values[key])
		elif field is SpinBox:
			field.set_value_no_signal(float(values[key]))
		elif field is LineEdit and field.text != str(values[key]):
			field.text = str(values[key])
	value = values

func _on_parameter_changed(new_value: Variant, parameter_name: String, type: int) -> void:
	if _updating:
		return
	var values: Dictionary = value.duplicate(true) if value is Dictionary else {}
	values[parameter_name] = int(new_value) if type == TYPE_INT else new_value
	_commit(signal_id, values)
