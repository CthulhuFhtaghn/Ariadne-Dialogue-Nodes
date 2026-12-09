@tool
extends GraphNode

signal modified
signal disconnection_from_request(from_node: String, from_port: int)
signal connection_shift_request(from_node: String, old_port: int, new_port: int)

@export var max_options := 4

var OptionScene := preload('res://addons/ariadne_dialogue_nodes/nodes/sub_nodes/DialogueNodeOption.tscn')
var undo_redo: EditorUndoRedoManager
var options: Array = []
var empty_option: BoxContainer
var first_option_index := 1
var base_color: Color = Color.WHITE
var _reordering := false

func _ready() -> void:
	add_option($Option)
	update_slots()

func _to_dict(graph: GraphEdit) -> Dictionary:
	var result := {}
	var links := {}
	for connection in graph.get_connections(name):
		links[connection.from_port] = connection.to_node
	for i in options.size():
		if options[i].text != '':
			result[i] = {'text': options[i].text, 'link': links.get(i, 'END'), 'condition': options[i].get_condition()}
	return {'options': result}

func _from_dict(dict: Dictionary) -> Array[String]:
	var links: Array[String] = []
	for option in options.duplicate():
		remove_option(option)
		option.queue_free()
	var port_indices: Array = dict.get('options', {}).keys()
	port_indices.sort()
	for idx in port_indices:
		var item := OptionScene.instantiate()
		add_option(item)
		item.set_text(dict.options[idx].text)
		var condition: Array[Dictionary] = []
		condition.assign(dict.options[idx].get('condition', []))
		item.set_condition(condition)
		links.append(dict.options[idx].link)
	if options.size() < max_options:
		add_option(OptionScene.instantiate())
	update_slots()
	return links

func add_option(option: BoxContainer, to_idx := -1) -> void:
	if option.get_parent() != self: add_child(option, true)
	if to_idx > -1: move_child(option, to_idx)
	
	option.undo_redo = undo_redo
	option.modified.connect(_on_modified)
	option.text_changed.connect(_on_option_text_changed.bind(option))
	option.focus_exited.connect(_on_option_focus_exited.bind(option))
	option.move_requested.connect(_on_move_requested.bind(option))
	option.delete_requested.connect(_on_delete_requested.bind(option))
	option.get_node('MoveUp').show()
	option.get_node('MoveDown').show()
	option.get_node('Delete').show()
	options.append(option)
	
	# sort options in the array
	options.sort_custom(func (op1, op2):
		return op1.get_index() < op2.get_index()
		)
	
	# shift slot connections
	if _reordering:
		return
	var index := options.find(option)
	for i in range(options.size() - 1, index, -1):
		if options[i].text != '':
			connection_shift_request.emit(name, i - 1, i)


func remove_option(option: BoxContainer) -> void:
	# shift slot connections
	var index := options.find(option)
	if not _reordering:
		for i in range(index, options.size() - 1):
			if options[i + 1].text != '':
				connection_shift_request.emit(name, i + 1, i)
	
	options.erase(option)
	option.modified.disconnect(_on_modified)
	option.text_changed.disconnect(_on_option_text_changed.bind(option))
	option.focus_exited.disconnect(_on_option_focus_exited.bind(option))
	option.move_requested.disconnect(_on_move_requested.bind(option))
	option.delete_requested.disconnect(_on_delete_requested.bind(option))
	
	if option.get_parent() == self: remove_child(option)


func update_slots() -> void:
	clear_all_slots()
	set_slot($Body.get_index(), true, 0, base_color, false, 0, base_color)
	for index in options.size():
		var option = options[index]
		set_slot(option.get_index(), false, 0, base_color, option.text != '', 0, base_color)
		option.get_node('MoveUp').disabled = index == 0 or option.text.is_empty()
		option.get_node('MoveDown').disabled = index + 1 >= options.size() or options[index + 1].text.is_empty() or option.text.is_empty()
		option.get_node('Delete').disabled = option.text.is_empty()


func _answer_links() -> Dictionary:
	var links := {}
	var graph := get_parent() as GraphEdit
	if graph:
		for connection in graph.get_connection_list():
			if connection.from_node == name and connection.from_port < options.size():
				links[options[connection.from_port]] = connection.duplicate()
	return links


func _apply_answer_order(order: Array, links: Dictionary) -> void:
	var graph := get_parent() as GraphEdit
	if graph:
		for connection in graph.get_connection_list():
			if connection.from_node == name:
				graph.disconnect_node(name, connection.from_port, connection.to_node, connection.to_port)
	_reordering = true
	for option in options.duplicate():
		if not order.has(option):
			remove_option(option)
	for option in order:
		if not options.has(option):
			add_option(option)
		option.set_text(option.text)
	options = order.duplicate()
	for index in options.size():
		move_child(options[index], first_option_index + index)
	_reordering = false
	update_slots()
	if graph:
		for index in options.size():
			if links.has(options[index]):
				var connection: Dictionary = links[options[index]]
				graph.connect_node(name, index, connection.to_node, connection.to_port)
	modified.emit()


func _change_answer_order(new_order: Array, action: String) -> void:
	var old_order := options.duplicate()
	var links := _answer_links()
	if not undo_redo:
		_apply_answer_order(new_order, links)
		return
	undo_redo.create_action(action)
	undo_redo.add_do_method(self, '_apply_answer_order', new_order, links)
	undo_redo.add_undo_method(self, '_apply_answer_order', old_order, links)
	for option in old_order:
		if not new_order.has(option):
			undo_redo.add_undo_reference(option)
	for option in new_order:
		if not old_order.has(option):
			undo_redo.add_do_reference(option)
	undo_redo.commit_action()


func _on_move_requested(direction: int, option: BoxContainer) -> void:
	var index := options.find(option)
	var destination := index + direction
	if index < 0 or destination < 0 or destination >= options.size() or options[destination].text.is_empty():
		return
	var order := options.duplicate()
	order[index] = order[destination]
	order[destination] = option
	_change_answer_order(order, 'Move answer')


func _on_delete_requested(option: BoxContainer) -> void:
	if not options.has(option) or option.text.is_empty():
		return
	var order := options.duplicate()
	order.erase(option)
	if order.is_empty() or not order[-1].text.is_empty():
		var blank := OptionScene.instantiate()
		order.append(blank)
	_change_answer_order(order, 'Delete answer')


func _on_option_text_changed(new_text: String, option: BoxContainer) -> void:
	if not undo_redo: return
	
	var idx := option.get_index()
	
	# case 0: option was queued for deletion but changed from '' to 'something'
	if option == empty_option:
		if new_text == '': return
		undo_redo.create_action('Set option text')
		undo_redo.add_do_method(option, 'set_text', new_text)
		undo_redo.add_do_method(self, 'update_slots')
		undo_redo.add_do_method(self, '_on_modified')
		undo_redo.add_undo_method(self, '_on_modified')
		undo_redo.add_undo_method(option, 'set_text', option.text)
		undo_redo.add_undo_method(self, 'update_slots')
		undo_redo.commit_action()
		empty_option = null
		return
	
	if new_text == option.text: return
	
	# case 1: option changed from '' to 'something'
	if option.text == '':
		if idx == (get_child_count() - 1) and options.size() < max_options:
			var new_option = OptionScene.instantiate()
			
			undo_redo.create_action('Set option text')
			undo_redo.add_do_method(option, 'set_text', new_text)
			undo_redo.add_do_method(self, 'add_option', new_option)
			undo_redo.add_do_method(self, 'update_slots')
			undo_redo.add_do_reference(new_option)
			undo_redo.add_do_method(self, '_on_modified')
			undo_redo.add_undo_method(self, '_on_modified')
			undo_redo.add_undo_method(option, 'set_text', option.text)
			undo_redo.add_undo_method(self, 'remove_option', new_option)
			undo_redo.add_undo_method(self, 'update_slots')
			undo_redo.add_undo_method(self, 'set_size', size)
			undo_redo.commit_action()
			return
	
	# case 2: option changed from 'something' to ''
	elif new_text == '':
		if idx != (get_child_count() - 1):
			empty_option = option
			return
		disconnection_from_request.emit(name, idx - first_option_index)
	
	# case 3: text changed from something to something else (neither are '')
	undo_redo.create_action('Set option text')
	undo_redo.add_do_method(option, 'set_text', new_text)
	undo_redo.add_do_method(self, 'update_slots')
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_method(option, 'set_text', option.text)
	undo_redo.add_undo_method(self, 'update_slots')
	undo_redo.commit_action()


func _on_option_focus_exited(option: BoxContainer) -> void:
	if not undo_redo: return
	if option == empty_option:
		empty_option = null
		_on_delete_requested(option)


func _on_modified() -> void:
	modified.emit()
