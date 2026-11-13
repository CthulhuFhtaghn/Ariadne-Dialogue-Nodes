@tool
extends GraphNode

signal modified
signal disconnection_from_request(from_node: String, from_port: int)
signal connection_shift_request(from_node: String, old_port: int, new_port: int)

@export var max_options := 4

var OptionScene := preload('res://addons/celest_dialogue_nodes/nodes/sub_nodes/DialogueNodeOption.tscn')
var undo_redo: EditorUndoRedoManager
var options: Array = []
var empty_option: BoxContainer
var first_option_index := 1
var base_color: Color = Color.WHITE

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
	for idx in dict.get('options', {}):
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
	options.append(option)
	
	# sort options in the array
	options.sort_custom(func (op1, op2):
		return op1.get_index() < op2.get_index()
		)
	
	# shift slot connections
	var index := options.find(option)
	for i in range(options.size() - 1, index, -1):
		if options[i].text != '':
			connection_shift_request.emit(name, i - 1, i)


func remove_option(option: BoxContainer) -> void:
	# shift slot connections
	var index := options.find(option)
	for i in range(index, options.size() - 1):
		if options[i + 1].text != '':
			connection_shift_request.emit(name, i + 1, i)
	
	options.erase(option)
	option.modified.disconnect(_on_modified)
	option.text_changed.disconnect(_on_option_text_changed.bind(option))
	option.focus_exited.disconnect(_on_option_focus_exited.bind(option))
	
	if option.get_parent() == self: remove_child(option)


func update_slots() -> void:
	set_slot($Body.get_index(), true, 0, base_color, false, 0, base_color)
	for option in options:
		set_slot(option.get_index(), false, 0, base_color, option.text != '', 0, base_color)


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
	
	# case 2: remove option when focus exits
	if option == empty_option:
		var idx := option.get_index()
		
		disconnection_from_request.emit(name, idx - first_option_index)
		
		undo_redo.create_action('Remove option')
		undo_redo.add_do_method(self, 'remove_option', option)
		# if the last option has some text, then create a new empty option
		if options[-1].text != '':
			var new_option = OptionScene.instantiate()
			undo_redo.add_do_method(self, 'add_option', new_option)
			undo_redo.add_do_reference(new_option)
			undo_redo.add_undo_method(self, 'remove_option', new_option)
		undo_redo.add_do_method(self, 'update_slots')
		undo_redo.add_do_method(self, '_on_modified')
		undo_redo.add_undo_method(self, '_on_modified')
		undo_redo.add_undo_method(self, 'add_option', option, idx)
		undo_redo.add_undo_method(option, 'set_text', option.text)
		undo_redo.add_undo_method(self, 'update_slots')
		undo_redo.commit_action()
		empty_option = null


func _on_modified() -> void:
	modified.emit()
