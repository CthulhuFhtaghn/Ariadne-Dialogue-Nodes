@tool
## A parser for reading and processing [param AriadneDialogueData] files
@icon('res://addons/ariadne_dialogue_nodes/icons/DialogueParser.svg')
class_name AriadneDialogueParser
extends Node
# TODO : Fix [wait] bbcode

## Triggered when a dialogue has started. Passes [param id] of the dialogue tree as defined in the StartNode.
signal dialogue_started(id: String)
## Triggered when a single dialogue block has been processed.
## Passes [param speaker] which can be a [String] or a [param AriadneCharacter] resource, a [param dialogue] containing the text to be displayed
## and an [param options] list containing the texts for each option.
signal dialogue_processed(speaker: Variant, dialogue: String, options: Array[String])
## Triggered when an option is selected
signal option_selected(idx: int)
## Triggered when a SignalNode is encountered while processing the dialogue.
## Passes a [param value] defined in the SignalNode in the tree.
signal dialogue_signal(value: String)
## Triggered by a registered signal node, passing its identifier and typed value.
## Signals without a value pass [code]null[/code] as the value.
signal dialogue_named_signal(signal_name: String, value: Variant)
## Triggered when a variable value is changed.
## Passes the [param variable_name] along with it's [param value]
signal variable_changed(variable_name: String, value)
## Triggered when a dialogue tree has ended processing and reached the end of the dialogue.
signal dialogue_ended
## Emitted when a node is processed, including nodes that do not display text.
signal node_visited(node_name: String, dialogue_data: AriadneDialogueData)
signal trace_event(node_name: String, description: String, dialogue_data: AriadneDialogueData)

## Contains the [param AriadneDialogueData] resource created using the Dialogue Nodes editor. It may contain nested [param AriadneDialogueData] when processing a [param NestNode].[br]
## Note: Only use [member load_data] or [member set_data] to set its value.
@export var data: AriadneDialogueData
## Skip condition checks when processing options in the current dialog.
@export var skip_options_condition_checks := false

## Contains the variable data from the [param AriadneDialogueData] parsed in an easy to access dictionary.[br]
## Example: [code]{ "COINS": 10, "NAME": "Obama", "ALIVE": true }[/code]
var character_variables: Dictionary = {}
var variables: Dictionary
## Contains all the [param AriadneCharacter] resources loaded from the path in the [member data].
var characters: Array[AriadneCharacter]

var _running := false
var _option_links := []
var _data: Array[AriadneDialogueData] = []
var _characters: Array[Array] = []
var _nest_links: Array[String] = []
var _last_speaker: Variant = ''
var _last_dialogue := ''
var _current_node := ''

const CustomNodes := preload('res://addons/ariadne_dialogue_nodes/custom_nodes.gd')


## Loads the [param AriadneDialogueData] resource from the given [param path]. The loaded resource can be accessed using [member data].
func load_data(path: String) -> void:
	if not path.ends_with('.tres'): return
	var new_data := ResourceLoader.load(path, '', ResourceLoader.CACHE_MODE_IGNORE)
	if not new_data is AriadneDialogueData: return
	set_data(new_data)


## Setter for [member data].
func set_data(new_data: AriadneDialogueData) -> void:
	# TODO : find out why empty data is being sent when adding file from inspector
	data = new_data
	_data.clear()
	_characters.clear()
	_nest_links.clear()
	variables.clear()
	character_variables.clear()
	characters.clear()
	_last_speaker = ''
	_last_dialogue = ''
	
	if not data: return
	
	if data.get('variables'):
		for var_name in data.variables:
			variables[var_name] = data.variables[var_name].value
	
	characters = data.characters.duplicate()


## Starts processing the dialogue data set in [member data], starting with the Start Node with its ID set to [param start_id].
func start(start_id: String) -> void:
	if not data:
		printerr('No dialogue data loaded!')
		return
	if not data.starts.has(start_id):
		printerr('Start ID ', start_id, ' not found in dialogue data!')
		return
	
	_running = true
	if _nest_links.size() == 0:
		dialogue_started.emit(start_id)
	_proceed(data.starts[start_id])


## Stops processing the dialogue tree.
func stop() -> void:
	_running = false
	dialogue_ended.emit()


## Continues processing the dialogue tree from the node connected to the option at [param idx].
func select_option(idx: int) -> void:
	if not _running: return
	
	if idx < 0 or idx >= _option_links.size():
		printerr('Option idx ', idx, ' is not selectable.')
		return
	
	option_selected.emit(idx)
	_proceed(_option_links[idx])


## Returns [code]true[/code] if the [AriadneDialogueParser] is processing a dialogue tree.
func is_running() -> bool: return _running


# Proceeds the parser to the next node and runs its corresponding _process_* function.
func _proceed(node_name: String) -> void:
	if not _running: return
	if node_name == 'END':
		if _nest_links.size() > 0:
			# resume from previous data
			data = _data.pop_back()
			characters = _characters.pop_back()
			_proceed(_nest_links.pop_back())
		else:
			stop()
		return
	
	var process_functions := [
		_process_start,
		_process_dialogue,
		func(_fields): pass, # comment
		_process_signal,
		_process_set,
		_process_condition,
		_process_nest,
		_process_fork,
		func(_fields): pass, # NodeGroup
		_process_named_signal,
		_process_response,
		_process_random,
		_process_set_character_variable,
	]
	
	if not data.nodes.has(node_name):
		push_error('Dialogue node %s does not exist; ending dialogue.' % node_name)
		stop()
		return
	var id := int(node_name.split('_')[0])
	_current_node = node_name
	node_visited.emit(node_name, data)
	if id >= 0 and id < process_functions.size():
		process_functions[id].call(data.nodes[node_name])
		return
	# Project-specific node types are configured in Project Settings.
	var processor = CustomNodes.processor(id)
	if processor == null:
		push_error('No processor for dialogue node type %d (%s). Set it in Project Settings > Ariadne Dialogue Nodes > Custom Nodes.' % [id, node_name])
		_proceed(str(data.nodes[node_name].get('link', 'END')))
		return
	processor.process(self, data.nodes[node_name])


# Processes the start node data (dict).
func _process_start(dict: Dictionary) -> void:
	_proceed(dict.link)


# Processes the dialogue node data (dict).
func _process_dialogue(dict: Dictionary) -> void:
	var speaker = _resolve_speaker(dict.speaker)

	var dialogue_text = _parse_variables(dict.dialogue)
	dialogue_text = tr(dialogue_text)
	if speaker is AriadneCharacter:
		dialogue_text = speaker.format_line(dialogue_text)
	_last_speaker = speaker
	_last_dialogue = dialogue_text
	if dict.has('options'):
		push_error('Dialogue nodes use link; place answers in a separate Response node.')
		stop()
		return
	var next_name := str(dict.get('link', 'END'))
	# A directly connected Response displays its answers together with this line.
	if next_name.begins_with('10_') and data.nodes.has(next_name):
		_current_node = next_name
		node_visited.emit(next_name, data)
		_process_response(data.nodes[next_name])
		return
	_option_links.assign([next_name])
	dialogue_processed.emit(speaker, dialogue_text, [''] as Array[String])


func _process_response(dict: Dictionary) -> void:
	var option_texts: Array[String] = []
	_option_links.clear()
	for option in dict.get('options', {}).values():
		if option.get('condition', []).is_empty() or _check_condition(option.condition) or skip_options_condition_checks:
			option_texts.append(_parse_variables(option.text))
			_option_links.append(option.link)
	if option_texts.is_empty():
		option_texts.append('')
		_option_links.append('END')
	dialogue_processed.emit(_last_speaker, _last_dialogue, option_texts)


# Processes the signal node data (dict).
func _process_signal(dict: Dictionary) -> void:
	if dict.has('signal_name'):
		_process_named_signal(dict)
		return
	dialogue_signal.emit(dict.signalValue)
	_proceed(dict.link)


func _process_named_signal(dict: Dictionary) -> void:
	trace_event.emit(_current_node, 'Signal %s = %s' % [dict.signal_name, str(dict.value)], data)
	dialogue_named_signal.emit(dict.signal_name, dict.value)
	_proceed(dict.link)


# Processes the set node data (dict).
func _process_set(dict: Dictionary) -> void:
	if not variables.has(dict.variable):
		printerr('Variable ', dict.variable, ' not found in variables list')
		_proceed(dict.link)
		return
	
	var type = typeof(variables[dict.variable])
	var value = dict.value
	var operator = dict.type
	
	# set datatype of value
	match typeof(variables[dict.variable]):
		TYPE_STRING:
			value = str(value)

			# check for invalid operators
			if operator > 2:
				printerr('Invalid operator for type: String')
				_proceed(dict.link)
				return
		TYPE_INT:
			value = int(value)
		TYPE_FLOAT:
			value = float(value)
		TYPE_BOOL:
			value = (value == 'true') if value is String else bool(value)

			# check for invalid operators
			if operator > 0:
				printerr('Invalid operator for type: Boolean')
				_proceed(dict.link)
				return

	# perform operation
	match operator:
		0:
			variables[dict.variable] = value
		1:
			variables[dict.variable] += value
		2:
			variables[dict.variable] -= value
		3:
			variables[dict.variable] *= value
		4:
			variables[dict.variable] /= value
	
	variable_changed.emit(dict.variable, variables[dict.variable])
	_proceed(dict.link)


# Processes the condition node data (dict).
func _process_condition(dict: Dictionary) -> void:
	var result = _check_condition(dict['condition'])
	trace_event.emit(_current_node, 'Condition: %s' % str(result), data)
	_proceed(dict[str(result).to_lower()])


# Processes the fork node data (dict).
func _process_fork(dict : Dictionary) -> void:
	var result = dict.default
	var forks = dict.forks
	# index traversal to ensure they're checked in order
	for i in range(0, forks.size()):
		if _check_condition(forks[i].condition):
			result = forks[i].link
			break
	trace_event.emit(_current_node, 'Fork -> %s' % str(result), data)
	_proceed(result)


# Checks the condition based on dict.value1, dict.value2 and dict.operator
func _check_condition(conditions: Array) -> bool:
	var result := true
	var combiner := 1
	
	for dict: Dictionary in conditions:
		if dict.is_empty(): continue
		
		var value1 = dict.value1
		var value2 = dict.value2
		
		# get variables if needed
		if value1.count('{{') > 0:
			value1 = _parse_variables(value1)
		if value2.count('{{') > 0:
			value2 = _parse_variables(value2)
		
		# evaluate values if neither values contain any alphabets (otherwise treat them as strings)
		var regex := RegEx.new()
		regex.compile('[a-zA-Z]+')
		if not regex.search(value1) and not regex.search(value2):
			var expression := Expression.new()
			
			if expression.parse(value1) != OK:
				printerr(expression.get_error_text(), ' ', value1)
				return false
			value1 = expression.execute()
			
			if expression.parse(value2) != OK:
				printerr(expression.get_error_text(), ' ', value2)
				return false
			value2 = expression.execute()
		
		# perform operation
		var cur_result : bool
		match dict.operator:
			0: cur_result = value1 == value2
			1: cur_result = value1 != value2
			2: cur_result = value1 > value2
			3: cur_result = value1 < value2
			4: cur_result = value1 >= value2
			5: cur_result = value1 <= value2
			_: cur_result = false
		
		# combine results using AND/OR
		match combiner:
			0: result = result or cur_result
			1: result = result and cur_result
		if dict.has('combiner'):
			combiner = dict.combiner
	
	return result


# Processes the nest node data (dict).
func _process_nest(dict: Dictionary) -> void:
	var path := String(dict.get('file_path', '')).strip_edges()
	var new_data := data
	if not path.is_empty():
		if not path.ends_with('.tres'):
			printerr('Invalid file: ', path)
			_proceed(dict.link)
			return
		new_data = ResourceLoader.load(path, '', ResourceLoader.CACHE_MODE_IGNORE) as AriadneDialogueData
		if not new_data:
			printerr('Invalid resource type: resource must be AriadneDialogueData')
			_proceed(dict.link)
			return
	if not new_data.starts.has(dict.start_id):
		printerr('Nest start ID not found: ', dict.start_id)
		_proceed(dict.link)
		return
	_data.push_back(data)
	_characters.push_back(characters.duplicate())
	_nest_links.push_back(dict.link)
	data = new_data
	
	for var_name in data.variables:
		if variables.has(var_name): continue
		variables[var_name] = data.variables[var_name].value
	
	characters.clear()
	characters = data.characters.duplicate()
	
	start(dict.start_id)


# Replaces all {{}} variables with their corresponding values in the value string.
# If variable is not found in [member DialogueParse.variables], it is substituted with an empty string along with a console error.
func _parse_variables(value: String) -> String:
	# check for missing }}
	if value.count('{{') != value.count('}}'):
		printerr('Failed to parse variables. Missing {{ or }}.')
		return value
	
	# format floats to display properly
	var formatted_variables := {}
	for key in variables.keys():
		if variables[key] is float:
			formatted_variables[key] = '%0.2f' % variables[key]
		else:
			formatted_variables[key] = variables[key]
	
	# add invalid variables as '' in formatted_variables
	for key in _parse_variable_names(value):
		if not variables.has(key):
			printerr('Unknown variable ', key, ' in string.')
			formatted_variables[key] = ''
	
	return value.format(formatted_variables, '{{_}}')


# Returns a list of all the variables in a string denoted in {{}}.
func _parse_variable_names(value: String) -> Array:
	var regex := RegEx.new()
	regex.compile('{{([^{}]+)}}')
	var results = regex.search_all(value)
	results = results.map(func(val): return val.get_string(1))
	return results


# FIXME : Length calculation is borked when the value has [, ] unrelated to any bbcodes.
# Updates all the [wait] bbcode tags in the given text to include additional info about the text
func _update_wait_tags(node: RichTextLabel, value: String) -> String:
	# Empty string freezes dialogues
	if value == '':
		value = ' '
	
	# add a wait if none present at beginning
	if not value.begins_with('[wait'):
		value = '[wait]' + value + '[/wait]'
	
	# find the actual position of the last character sans bbcode
	value = value.replace('\n', ' ').replace('[br]', '\n')
	node.text = value
	
	var text_length := node.get_parsed_text().length() - value.count('\n')
	
	# update [wait] with last attribute for showing options
	var idx := 0
	var char_idx := -1
	var char_count := 0
	var waits := []
	while idx < value.length():
		match value[idx]:
			'[':
				var open_tag_start := value.findn('[wait', idx)
				var open_tag_end := value.findn(']', idx)
				var end_tag := value.findn('[/wait]', idx)
				
				var img_tag := value.findn('[img', idx)
				var img_tag_end := value.findn('[/img]', idx)
				
				if open_tag_start == idx:
					var start_idx := char_idx + 1
					waits.push_back({ 'at': open_tag_end, 'start': start_idx })
					idx = open_tag_end + 1
				elif end_tag == idx:
					var start_data: Dictionary = waits.pop_back()
					var insert_text := ' start='+str(start_data.start)+' last='+str(start_data.last)+' length='+str(text_length)
					value = value.insert(start_data.at, insert_text)
					idx = end_tag + insert_text.length() + 7
				elif img_tag == idx:
					idx = img_tag_end + 6
				else:
					idx = open_tag_end + 1
			'\n':
				idx += 1
			_:
				idx += 1
				char_idx += 1
				char_count += 1
				if waits.size():
					waits[-1]['last'] = char_count - 1
	
	# insert waits if any left
	while len(waits) > 0:
		var start_data: Dictionary = waits.pop_back()
		var insert_text := ' start='+str(start_data.start)+' last='+str(char_count - 1)+' length='+str(text_length)
		value = value.insert(start_data.at, insert_text)
	
	return value


# Only connected outputs with positive, finite weights participate.
func _process_random(dict: Dictionary) -> void:
	var candidates: Array[Dictionary] = []
	var largest := 0.0
	for output in dict.get('outputs', []):
		var weight := float(output.get('weight', 1.0))
		if output.get('link', 'END') == 'END' or not is_finite(weight) or weight <= 0.0:
			continue
		candidates.append(output)
		largest = maxf(largest, weight)
	if candidates.is_empty():
		trace_event.emit(_current_node, 'Random: no eligible outputs', data)
		_proceed('END')
		return
	var total := 0.0
	for output in candidates:
		total += float(output.weight) / largest
	var roll := randf() * total
	var chosen: Dictionary = candidates[-1]
	for output in candidates:
		roll -= float(output.weight) / largest
		if roll < 0.0:
			chosen = output
			break
	trace_event.emit(_current_node, 'Random: ' + str(chosen.link), data)
	_proceed(chosen.link)


func _resolve_speaker(value: Variant) -> Variant:
	if value is Dictionary:
		var variable_name := str(value.get('character_variable', ''))
		if not character_variables.has(variable_name):
			push_warning('Character variable has no assignment: ' + variable_name)
			return variable_name
		return character_variables[variable_name]
	if value is AriadneCharacter or value is String:
		return value
	if value is int and value >= 0 and value < characters.size():
		return characters[value]
	return ''

func _process_set_character_variable(dict: Dictionary) -> void:
	var variable_name := str(dict.get('variable', ''))
	if variable_name.is_empty():
		push_warning('SetCharacterVariable has no selected variable')
	else:
		character_variables[variable_name] = _resolve_speaker(dict.get('speaker', ''))
		trace_event.emit(_current_node, 'Set character variable: ' + variable_name, data)
	_proceed(dict.get('link', 'END'))
