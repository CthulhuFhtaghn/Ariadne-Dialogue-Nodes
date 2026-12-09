@tool
extends Control


@onready var file_menu := $Main/ToolBar/FileMenu
@onready var debug_menu := $Main/ToolBar/DebugMenu
@onready var add_menu := $Main/ToolBar/AddMenu
@onready var run_menu := $Main/ToolBar/RunMenu
@onready var workspace := $Main/Workspace
@onready var side_panel := $Main/Workspace/SidePanel
@onready var files := $Main/Workspace/SidePanel/Files
@onready var panel_toggle := $Main/Statusbar/PanelToggle
@onready var version_number := $Main/Statusbar/VersionNumber
@onready var dialogue_background := $DialogueBackground
@onready var dialogue_box := $DialogueBox
@onready var tools_tabs: TabContainer = $Main/Workspace/SidePanel/Data/Tools
@onready var search_query: LineEdit = $Main/Workspace/SidePanel/Data/Tools/Search/Query
@onready var search_results: ItemList = $Main/Workspace/SidePanel/Data/Tools/Search/Results
@onready var problem_results: ItemList = $Main/Workspace/SidePanel/Data/Tools/Problems/Results
@onready var trace_results: ItemList = $Main/Workspace/SidePanel/Data/Tools/Trace/Results
@onready var stop_button: Button = $Main/ToolBar/Stop
@onready var run_confirmation: ConfirmationDialog = $RunConfirmation

var undo_redo: EditorUndoRedoManager
var graph: GraphEdit
var variables: VBoxContainer
var _debug := false
var _add_menu_initialized := false
var _pending_start := ''
var _pending_graph: GraphEdit
var _trace_node := ''


func _ready() -> void:
	file_menu.get_popup().id_pressed.connect(files._on_toolbar_menu_pressed)
	run_menu.get_popup().id_pressed.connect(run_tree)
	debug_menu.get_popup().id_pressed.connect(_on_debug_menu_pressed)
	
	dialogue_box.dialogue_started.connect(_on_dialogue_started)
	dialogue_box.option_selected.connect(_on_dialogue_option_selected)
	dialogue_box.dialogue_signal.connect(_on_dialogue_signal)
	dialogue_box.dialogue_named_signal.connect(_on_dialogue_named_signal)
	dialogue_box.variable_changed.connect(_on_dialogue_variable_changed)
	dialogue_box.dialogue_ended.connect(_on_dialogue_ended)
	dialogue_box._dialogue_parser.node_visited.connect(_on_node_visited)
	dialogue_box._dialogue_parser.trace_event.connect(_on_trace_event)
	
	var config := ConfigFile.new()
	config.load('res://addons/ariadne_dialogue_nodes/plugin.cfg')
	version_number.text = config.get_value('plugin', 'version')


func run_tree(start_node_idx: int) -> void:
	if not is_instance_valid(graph): return
	if start_node_idx < 0 or start_node_idx >= graph.starts.size(): return
	var count := _validate_graph(true)
	if count > 0:
		_pending_start = graph.starts[start_node_idx]
		_pending_graph = graph
		run_confirmation.dialog_text = '%d potential problem(s) found. Review the Problems tab or run anyway.' % count
		run_confirmation.popup_centered()
		return
	_start_tree(graph.starts[start_node_idx])


func _start_tree(start_name: String) -> void:
	if not is_instance_valid(graph) or not graph.has_node(NodePath(start_name)): return
	trace_results.clear()
	_trace_node = ''
	side_panel.show()
	panel_toggle.button_pressed = true
	tools_tabs.current_tab = 2
	
	var start_node := graph.get_node(NodePath(start_name))
	var data: AriadneDialogueData = graph.get_data()
	var current: Dictionary = files.get_current_metadata()
	data.characters = current['data'].characters.duplicate()
	data.registered_signals = current['data'].registered_signals.duplicate()
	data.variables = variables.get_data()
	
	dialogue_box.data = data
	dialogue_background.show()
	stop_button.show()
	dialogue_box.start(start_node.start_id)


func _on_run_confirmed() -> void:
	if graph == _pending_graph:
		_start_tree(_pending_start)
	_on_run_canceled()


func _on_run_canceled() -> void:
	_pending_start = ''
	_pending_graph = null


func _on_stop_pressed() -> void:
	dialogue_box.stop()


func _on_debug_menu_pressed(idx: int) -> void:
	var popup: PopupMenu = debug_menu.get_popup()
	match (idx):
		0:
			_debug = !_debug
			popup.set_item_checked(idx, _debug)
		1:
			dialogue_box.skip_options_condition_checks = !dialogue_box.skip_options_condition_checks
			popup.set_item_checked(idx, dialogue_box.skip_options_condition_checks)


func _on_run_menu_about_to_popup() -> void:
	if not is_instance_valid(graph): return
	
	run_menu.get_popup().clear()
	
	if graph.starts.size() == 0:
		run_menu.get_popup().add_item('Add a Start Node first!')
		run_menu.get_popup().set_item_disabled(0, true)
		return
	
	graph.starts.sort_custom(func (node_name1, node_name2):
		var id1: String = graph.get_node(NodePath(node_name1)).start_id
		var id2: String = graph.get_node(NodePath(node_name2)).start_id
		return id1 < id2
		)
	
	for index in graph.starts.size():
		var start_node_name: String = graph.starts[index]
		var start_id: String = graph.get_node(NodePath(start_node_name)).start_id
		if start_id != '':
			run_menu.get_popup().add_item(start_id, index)


func _on_files_changed() -> void:
	add_menu.visible = files.item_count > 0
	run_menu.visible = add_menu.visible
	
	if is_instance_valid(graph):
		graph.run_requested.disconnect(run_tree)
		if graph.modified.is_connected(_on_graph_modified):
			graph.modified.disconnect(_on_graph_modified)
	
	if files.item_count == 0:
		graph = null
		variables = null
		search_results.clear()
		problem_results.clear()
		trace_results.clear()
		return
	
	var new_metadata: Dictionary = files.get_current_metadata()
	
	if new_metadata.is_empty():
		graph = null
		variables = null
		return
	
	graph = new_metadata['graph']
	graph.run_requested.connect(run_tree)
	graph.modified.connect(_on_graph_modified)
	variables = new_metadata['variables']
	_on_search_changed(search_query.text)
	problem_results.clear()
	trace_results.clear()
	
	if not _add_menu_initialized and is_instance_valid(graph):
		graph.init_add_menu(add_menu.get_popup())
		_add_menu_initialized = true


func _on_files_toggle_button_pressed() -> void:
	side_panel.visible = panel_toggle.button_pressed


func _on_version_number_pressed() -> void:
	DisplayServer.clipboard_set('v'+version_number.text)


func _on_dialogue_background_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		dialogue_box.stop()
		
		if _debug:
			print('Dialogue canceled')


func _on_dialogue_started(id: String) -> void:
	if _debug:
		print_debug('Dialogue started: ', id)


func _on_dialogue_option_selected(idx: int) -> void:
	if idx >= 0 and idx < dialogue_box.options_container.get_child_count():
		var choice: Button = dialogue_box.options_container.get_child(idx)
		_add_result(trace_results, 'Selected answer %d: %s' % [idx + 1, choice.text], _trace_node)
	if _debug:
		print('Option selected. idx: ', idx, ', text: "', dialogue_box.options_container.get_child(idx).text, '"')


func _on_dialogue_variable_changed(var_name: String, value) -> void:
	_add_result(trace_results, 'Variable %s = %s' % [var_name, str(value)], _trace_node)
	variables.set_value(var_name, value)
	files.set_modified(files.cur_idx, true)
	
	if _debug:
		print('Variable changed:', var_name, ', value:', value)


func _on_dialogue_signal(value: String) -> void:
	_add_result(trace_results, 'Signal = %s' % value, _trace_node)
	if _debug:
		print('Dialogue emitted signal with value:', value)


func _on_dialogue_named_signal(signal_name: String, value: Variant) -> void:
	if _debug:
		print('Dialogue emitted signal:', signal_name, ', value:', value)


func _on_dialogue_ended() -> void:
	dialogue_background.hide()
	stop_button.hide()

	if _debug:
		print('Dialogue ended')


func _focus_node(node_name: String) -> void:
	if not is_instance_valid(graph) or node_name.is_empty(): return
	var node := graph.get_node_or_null(NodePath(node_name)) as GraphElement
	if not node: return
	graph.deselect_all_nodes()
	node.selected = true
	graph._on_node_selected(node)
	graph.scroll_offset = (node.position_offset + node.size * 0.5) * graph.zoom - graph.size * 0.5


func _add_result(list: ItemList, label: String, node_name: String = '') -> void:
	list.add_item(label)
	list.set_item_metadata(list.item_count - 1, node_name)


func _on_search_changed(query: String) -> void:
	search_results.clear()
	query = query.strip_edges().to_lower()
	if query.is_empty() or not is_instance_valid(graph): return
	for node in graph.get_children():
		if not node is GraphNode or not node.has_method('_to_dict'): continue
		var values: Array[String] = [node.title]
		var info: Dictionary = node._to_dict(graph)
		if info.has('dialogue'): values.append(str(info.dialogue))
		if info.has('speaker'):
			values.append(info.speaker.name if info.speaker is AriadneCharacter else str(info.speaker))
		if info.has('signal_name'): values.append(str(info.signal_name))
		if info.has('options'):
			for option in info.options.values(): values.append(str(option.get('text', '')))
		for value in values:
			if query in value.to_lower():
				_add_result(search_results, '%s: %s' % [node.title, value.replace('\n', ' ').left(80)], str(node.name))
				break


func _on_graph_modified() -> void:
	if not search_query.text.is_empty():
		_on_search_changed(search_query.text)


func _on_search_result_selected(index: int) -> void:
	_focus_node(search_results.get_item_metadata(index))


func _on_problem_selected(index: int) -> void:
	_focus_node(problem_results.get_item_metadata(index))


func _on_trace_selected(index: int) -> void:
	_focus_node(trace_results.get_item_metadata(index))


func _on_check_pressed() -> void:
	_validate_graph(true)


func _validate_graph(show_results := true) -> int:
	problem_results.clear()
	if not is_instance_valid(graph): return 0
	var definitions: Dictionary = {}
	var data: AriadneDialogueData = files.get_current_metadata()['data']
	for definition in data.registered_signals:
		if not definition or definition.identifier.strip_edges().is_empty():
			_add_result(problem_results, 'Signal identifier is empty')
		elif definitions.has(definition.identifier):
			_add_result(problem_results, 'Duplicate signal identifier: ' + definition.identifier)
		else:
			definitions[definition.identifier] = true
	var starts := {}
	for node in graph.get_children():
		if not node is GraphNode or not node.has_method('_to_dict'): continue
		var id := int(String(node.name).split('_')[0])
		var info: Dictionary = node._to_dict(graph)
		if node.has_method("get_validation_issues"):
			for issue in node.get_validation_issues():
				_add_result(problem_results, issue, node.name)
		if id == 0:
			var start_id: String = info.get('start_id', '')
			if start_id.strip_edges().is_empty():
				_add_result(problem_results, 'Start has no identifier', node.name)
			elif starts.has(start_id):
				_add_result(problem_results, 'Duplicate start identifier: ' + start_id, node.name)
			else: starts[start_id] = true
		if id in [3, 9] and info.has('signal_name') and not definitions.has(info.signal_name):
			_add_result(problem_results, 'Unknown signal: ' + str(info.signal_name), node.name)
		if id == 10:
			if info.get('options', {}).is_empty():
				_add_result(problem_results, 'Response has no answers', node.name)
			for index in node.options.size() - 1:
				if node.options[index].text.strip_edges().is_empty():
					_add_result(problem_results, 'Answer is empty', node.name)
		if id == 11:
			var eligible := false
			for output in info.outputs:
				if output.link != 'END' and output.weight > 0.0:
					eligible = true
			if not eligible:
				_add_result(problem_results, 'Random has no connected output with positive weight', node.name)
		for port in node.get_output_port_count():
			if id == 11 and port == node.get_output_port_count() - 1:
				continue
			if graph.get_connections(node.name, port).is_empty():
				_add_result(problem_results, '%s: output %d is unconnected (ends here)' % [node.title, port + 1], node.name)
	for connection in graph.get_connection_list():
		if not graph.has_node(NodePath(connection.from_node)) or not graph.has_node(NodePath(connection.to_node)):
			_add_result(problem_results, 'Connection points to a missing node', str(connection.from_node))
	for issue in files._check_nest_targets(files.cur_idx):
		_add_result(problem_results, issue.message, issue.node)
	var count := problem_results.item_count
	if count == 0: _add_result(problem_results, 'No problems found')
	if show_results or count > 0:
		side_panel.show()
		panel_toggle.button_pressed = true
		tools_tabs.current_tab = 1
	return count


func _on_node_visited(node_name: String, dialogue_data: AriadneDialogueData) -> void:
	var current: bool = dialogue_data == dialogue_box.data
	var node_name_for_link := node_name if current else ''
	_trace_node = node_name_for_link
	_add_result(trace_results, 'Node: ' + node_name, node_name_for_link)
	if current: _focus_node(node_name)


func _on_trace_event(node_name: String, description: String, dialogue_data: AriadneDialogueData) -> void:
	_add_result(trace_results, description, node_name if dialogue_data == dialogue_box.data else '')

