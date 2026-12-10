@tool
extends GraphEdit


signal modified
signal characters_updated(character_list: Array[AriadneCharacter])
signal run_requested(start_node_idx: int)

@export var NodeScenes: Array[PackedScene] = [
	preload('res://addons/ariadne_dialogue_nodes/nodes/StartNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/DialogueNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/CommentNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/SignalNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/SetNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/ConditionNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/NestNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/ForkNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/NodeGroup.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/SignalNode.tscn'), # Legacy node ID 9.
	preload('res://addons/ariadne_dialogue_nodes/nodes/ResponseNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/RandomNode.tscn'),
	preload('res://addons/ariadne_dialogue_nodes/nodes/SetCharacterVariable.tscn'),
]
## Project-specific node types (13+) come from Project Settings; see custom_nodes.gd.
const CustomNodes := preload('res://addons/ariadne_dialogue_nodes/custom_nodes.gd')
@export var detach_icon: Texture2D = preload('res://addons/ariadne_dialogue_nodes/icons/ExternalLink.svg')

@onready var popup_menu := $PopupMenu
@onready var connection_preview := $ConnectionPreview

const _duplicate_offset := Vector2(20, 20)
enum EditCommand { COPY = 100, CUT, PASTE, DUPLICATE, DELETE, SELECT_ALL }
# Graph fragments have their own clipboard shared by all open dialogue files.
# Text controls continue to use the OS clipboard independently.
static var _clipboard_data: Dictionary = {}
static var _clipboard_revision := 0
var _last_paste_revision := -1
var _paste_count := 0
var _context_selection: Array = []
const DIALOGUE_NODE_TYPE := 1
const ADD_PORT_ICON := preload('res://addons/ariadne_dialogue_nodes/icons/AddConnection.svg')
var port_icon_timer := 0.0
var pressed_output_node: StringName
var pressed_output_port := -1
var pressed_output_position := Vector2.ZERO
var _preview_generation := 0
var _hovered_output_node: StringName
var _hovered_output_port := -1
var _default_node_sizes: Dictionary = {}

var undo_redo: EditorUndoRedoManager
var starts: Array[String] = []
var cursor_pos := Vector2.ZERO
var selected_nodes := []
var request_node := ''
var request_port := -1
var last_character_variables: Array[String] = []
var last_character_list: Array[AriadneCharacter] = []
var registered_signals: Array[AriadneDialogueSignal] = []

var editor_settings: EditorSettings
var base_color: Color

func _ready() -> void:
	_ensure_input_routing()
	init_add_menu(popup_menu)
	popup_menu.add_separator('Edit selection')
	popup_menu.add_item('Copy', EditCommand.COPY, KEY_MASK_CTRL | KEY_C)
	popup_menu.add_item('Cut', EditCommand.CUT, KEY_MASK_CTRL | KEY_X)
	popup_menu.add_item('Paste', EditCommand.PASTE, KEY_MASK_CTRL | KEY_V)
	popup_menu.add_item('Duplicate', EditCommand.DUPLICATE, KEY_MASK_CTRL | KEY_D)
	popup_menu.add_item('Delete', EditCommand.DELETE, KEY_DELETE)
	popup_menu.add_item('Select All', EditCommand.SELECT_ALL, KEY_MASK_CTRL | KEY_A)
	
	if not Engine.is_editor_hint(): return
	editor_settings = EditorInterface.get_editor_settings()
	editor_settings.settings_changed.connect(update_slots_color)


func _process(delta: float) -> void:
	port_icon_timer += delta
	if port_icon_timer < 0.1:
		return
	port_icon_timer = 0.0
	_ensure_input_routing()
	_refresh_output_icons()


func _ensure_input_routing() -> void:
	focus_mode = Control.FOCUS_ALL
	if not gui_input.is_connected(_on_graph_gui_input):
		gui_input.connect(_on_graph_gui_input)


func _connect_element_input(node: GraphElement) -> void:
	var callback := _on_graph_element_gui_input.bind(node)
	if not node.gui_input.is_connected(callback):
		node.gui_input.connect(callback)


func _on_graph_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and _handle_edit_shortcut(event):
		accept_event()


func _on_graph_element_gui_input(event: InputEvent, node: GraphElement) -> void:
	if node.get_parent() != self:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
	elif event is InputEventKey:
		_on_graph_gui_input(event)


func _refresh_output_icons() -> void:
	# Index the wires once per pass. Looking them up per port made this
	# quadratic, which lagged large dialogues ten times a second.
	var connected := {}
	for connection in get_connection_list():
		connected['%s:%d' % [connection['from_node'], connection['from_port']]] = true
	for node in get_children():
		if node is GraphElement:
			_connect_element_input(node)
		if not node is GraphNode:
			continue
		if node.has_method("ensure_spare_output"):
			node.ensure_spare_output(self)
		_balance_branch_outputs(node)
		_center_input_port(node)
		for port in node.get_output_port_count():
			var slot: int = node.get_output_port_slot(port)
			var icon: Texture2D = null if connected.has('%s:%d' % [node.name, port]) else ADD_PORT_ICON
			if node.get_slot_custom_icon_right(slot) != icon:
				node.set_slot_custom_icon_right(slot, icon)


func _balance_branch_outputs(node: GraphNode) -> void:
	var spacer := node.get_node_or_null('PortBalance') as Control
	if not spacer or node.get_output_port_count() == 0:
		return
	var first_y := node.get_output_port_position(0).y
	var last_y := node.get_output_port_position(node.get_output_port_count() - 1).y
	var target_padding := maxf(0.0, spacer.custom_minimum_size.y + first_y + last_y - node.size.y)
	if absf(target_padding - spacer.custom_minimum_size.y) > 1.0:
		spacer.custom_minimum_size.y = target_padding
		node.reset_size()


func _center_input_port(node: GraphNode) -> void:
	if node.get_input_port_count() != 1:
		return
	var old_slot := node.get_input_port_slot(0)
	var best_slot := old_slot
	var best_distance := INF
	# Godot places slots on child rows, so choose the row nearest the visual
	# centre of the node's content without merging branch output ports.
	var target_y := node.size.y * 0.5 if node.has_node("PortBalance") else (node.size.y + node.get_titlebar_hbox().size.y) * 0.5
	for child in node.get_children():
		if not child is Control or not child.visible or child.is_set_as_top_level() or child.name == 'PortBalance':
			continue
		var center_y: float = child.position.y + child.size.y * 0.5
		var distance: float = absf(center_y - target_y)
		if distance < best_distance:
			best_distance = distance
			best_slot = child.get_index()
	if best_slot == old_slot:
		return
	var port_type := node.get_slot_type_left(old_slot)
	var port_color := node.get_slot_color_left(old_slot)
	node.set_slot_enabled_left(old_slot, false)
	node.set_slot_type_left(best_slot, port_type)
	node.set_slot_color_left(best_slot, port_color)
	node.set_slot_enabled_left(best_slot, true)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and _handle_edit_shortcut(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_update_connection_preview(event.position, event.button_mask != 0)
	if (not popup_menu.visible) and request_port > -1:
		request_node = ''
		request_port = -1
	if not is_visible_in_tree() or not event is InputEventMouseButton:
		return
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_clear_connection_preview()
		if _disconnect_connection_at(event.position):
			get_viewport().set_input_as_handled()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		if event.pressed:
			_clear_connection_preview()
		return
	if event.pressed:
		_clear_connection_preview()
		pressed_output_port = -1
		if not get_global_rect().has_point(event.position):
			return
		# GraphNode title bars consume the click without focusing GraphEdit.
		# Focus the canvas before GUI dispatch; text fields clicked inside a node
		# will then take their own focus and keep normal text shortcuts.
		grab_focus()
		for node in get_children():
			if not node is GraphNode:
				continue
			for port in node.get_output_port_count():
				var position: Vector2 = node.get_global_transform_with_canvas() * node.get_output_port_position(port)
				if event.position.distance_to(position) <= 10.0 and get_connections(node.name, port).is_empty():
					pressed_output_node = node.name
					pressed_output_port = port
					pressed_output_position = event.position
					return
	elif pressed_output_port >= 0:
		if event.position.distance_to(pressed_output_position) <= 10.0:
			call_deferred('_create_connected_copy', pressed_output_node, pressed_output_port)
		pressed_output_port = -1


func _update_connection_preview(viewport_position: Vector2, dragging: bool = false) -> void:
	if dragging or not is_visible_in_tree() or popup_menu.visible:
		_clear_connection_preview()
		return
	var local_position := get_global_transform_with_canvas().affine_inverse() * viewport_position
	if not Rect2(Vector2.ZERO, size).has_point(local_position):
		_clear_connection_preview()
		return
	for node in get_children():
		if not node is GraphNode or not node.visible:
			continue
		for port in node.get_output_port_count():
			var port_position: Vector2 = node.get_global_transform_with_canvas() * node.get_output_port_position(port)
			if viewport_position.distance_to(port_position) > 10.0 or not get_connections(node.name, port).is_empty():
				continue
			if _hovered_output_node == node.name and _hovered_output_port == port:
				return
			_clear_connection_preview()
			_hovered_output_node = node.name
			_hovered_output_port = port
			_measure_connection_preview(node, port, _preview_generation)
			return
	_clear_connection_preview()


func _clear_connection_preview() -> void:
	_preview_generation += 1
	_hovered_output_node = &''
	_hovered_output_port = -1
	connection_preview.outline_rect = Rect2()
	connection_preview.connection_points = PackedVector2Array()


func _measure_connection_preview(source: GraphNode, port: int, generation: int) -> void:
	var node_type := DIALOGUE_NODE_TYPE
	# Measure an off-screen instance so the outline reflects editor theme,
	# text scaling, and the default layout of each kind of node.
	var sample: GraphNode = node_scene(node_type).instantiate()
	sample.position = Vector2(-10000, -10000)
	sample.modulate.a = 0.0
	sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
	connection_preview.add_child(sample)
	for step in 4:
		await get_tree().process_frame
		if not is_instance_valid(sample):
			return
		if not is_instance_valid(source) or generation != _preview_generation:
			sample.queue_free()
			return
		_balance_branch_outputs(sample)
		_center_input_port(sample)
	if generation == _preview_generation and get_connections(source.name, port).is_empty():
		_default_node_sizes[node_type] = sample.size
		var preview_offset := _connected_node_position(source, port, sample.size) - source.position_offset
		var sample_origin: Vector2 = source.get_global_transform_with_canvas() * preview_offset
		var sample_end: Vector2 = source.get_global_transform_with_canvas() * (preview_offset + sample.size)
		var to_overlay: Transform2D = connection_preview.get_global_transform_with_canvas().affine_inverse()
		connection_preview.outline_rect = Rect2(to_overlay * sample_origin, (to_overlay * sample_end) - (to_overlay * sample_origin))
		if sample.get_input_port_count() > 0:
			var source_point: Vector2 = source.get_global_transform_with_canvas() * source.get_output_port_position(port)
			var target_point: Vector2 = source.get_global_transform_with_canvas() * (preview_offset + sample.get_input_port_position(0))
			var graph_transform := get_global_transform_with_canvas()
			var from_point: Vector2 = graph_transform.affine_inverse() * source_point
			var to_point: Vector2 = graph_transform.affine_inverse() * target_point
			var points := PackedVector2Array()
			for point in get_connection_line(from_point, to_point):
				points.append(to_overlay * (graph_transform * point))
			connection_preview.connection_points = points
	sample.queue_free()


func _connected_node_position(source: GraphNode, port: int, target_size: Vector2, ignored_node: GraphElement = null) -> Vector2:
	var position := source.position_offset + Vector2(source.size.x + 100.0, (source.size.y - target_size.y) / 2.0)
	var initial_rect := Rect2(position, target_size)
	var obstacle: GraphNode
	for child in get_children():
		if child is GraphNode and child != ignored_node and child.visible and initial_rect.intersects(Rect2(child.position_offset, child.size)):
			obstacle = child
			break
	if not obstacle:
		return position
	const GAP := 20.0
	var above := Vector2(position.x, obstacle.position_offset.y - target_size.y - GAP)
	var below := Vector2(position.x, obstacle.position_offset.y + obstacle.size.y + GAP)
	var prefer_below := source.get_output_port_count() > 1 and port > (source.get_output_port_count() - 1) / 2.0
	var candidates := [below, above] if prefer_below else [above, below]
	for candidate in candidates:
		var free := true
		for child in get_children():
			if child is GraphNode and child != ignored_node and child.visible and Rect2(candidate, target_size).intersects(Rect2(child.position_offset, child.size)):
				free = false
				break
		if free:
			return candidate
	return position


func _disconnect_connection_at(viewport_position: Vector2) -> bool:
	var graph_position := get_global_transform_with_canvas().affine_inverse() * viewport_position
	if not Rect2(Vector2.ZERO, size).has_point(graph_position):
		return false
	# Do not remove a wire through a node or one of its controls.
	for node in get_children():
		if node is GraphNode and node.visible:
			var node_position: Vector2 = node.get_global_transform_with_canvas().affine_inverse() * viewport_position
			if Rect2(Vector2.ZERO, node.size).has_point(node_position):
				return false
	var connection := get_closest_connection_at_point(graph_position, 8.0)
	if connection.is_empty():
		return false
	_on_disconnection_request(connection.from_node, connection.from_port, connection.to_node, connection.to_port)
	return true


func _create_connected_copy(source_name: StringName, port: int) -> void:
	_clear_connection_preview()
	var source := get_node_or_null(NodePath(source_name)) as GraphNode
	if not source or not get_connections(source_name, port).is_empty():
		return
	popup_menu.hide()
	request_node = source_name
	request_port = port
	var node_type := DIALOGUE_NODE_TYPE
	var target_size: Vector2
	if _default_node_sizes.has(node_type):
		target_size = _default_node_sizes[node_type]
	else:
		var sample: GraphNode = node_scene(node_type).instantiate()
		target_size = sample.size.max(sample.custom_minimum_size)
		sample.free()
	cursor_pos = _connected_node_position(source, port, target_size)
	var created := _on_add_menu_pressed(node_type)
	if created:
		_finish_centering_connected_node(created, cursor_pos, source, port)


func _finish_centering_connected_node(node: GraphElement, initial_position: Vector2, source: GraphNode, port: int) -> void:
	# Let the editor theme and any automatic port layout finish sizing the node.
	for step in 6:
		await get_tree().process_frame
		if not is_instance_valid(node) or not is_instance_valid(source) or node.get_parent() != self or node.position_offset != initial_position:
			return
		if node is GraphNode:
			_balance_branch_outputs(node)
	await get_tree().process_frame
	if not is_instance_valid(node) or not is_instance_valid(source) or node.get_parent() != self or node.position_offset != initial_position:
		return
	node.position_offset = _connected_node_position(source, port, node.size, node)
	var group := _group_of(node.name)
	if group:
		# Refit the NodeGroup around the node's final position and size.
		attach_graph_element_to_frame(node.name, group.name)


func get_data() -> AriadneDialogueData:
	var data := AriadneDialogueData.new()
	data.character_variables = last_character_variables.duplicate()
	
	# get start nodes and their trees
	for start in starts:
		var start_node := get_node(NodePath(start))
		data = start_node.tree_to_data(self, data)
	
	# get stray nodes
	data.strays.clear()
	for node in get_children():
		if node is GraphElement and not data.nodes.has(node.name):
			data.strays.append(node.name)
			data.nodes[node.name] = node._to_dict(self)
			data.nodes[node.name]['offset'] = node.position_offset
		elif node is GraphNode and String(node.name).begins_with('0_') and not data.starts.values().has(String(node.name)):
			# Duplicate start IDs cannot both be dictionary keys. Keep the other
			# start in the graph so validation does not turn a save into data loss.
			data.strays.append(node.name)
	
	return data


func load_data(data: AriadneDialogueData) -> void:
	last_character_variables = data.character_variables.duplicate()
	# clear graph
	clear_connections()
	for node in get_children():
		if node is GraphElement:
			remove_child(node)
			node.queue_free()
	starts.clear()
	selected_nodes.clear()
	request_node = ''
	request_port = -1
	
	# Initialize every node and its dynamic ports before connecting any wires.
	var outgoing := {}
	for node_name in data.nodes:
		var fields: Dictionary = data.nodes[node_name]
		var type := int(String(node_name).get_slice('_', 0))
		var element := add_node(type, node_name, fields['offset'])
		outgoing[node_name] = element._from_dict(fields)

	for node_name in outgoing:
		var links: Array = outgoing[node_name]
		for port in links.size():
			var target: String = links[port]
			if target == 'END':
				continue
			if not data.nodes.has(target):
				push_warning('Dialogue node %s refers to missing node %s' % [node_name, target])
				continue
			connect_node(node_name, port, target, 0)

	update_slots_color()
	
	# call after loading hooks for nodes
	for node in get_children():
		if node.has_method('_after_loaded'):
			node._after_loaded(self)


## Returns the scene for node type [param id]: built-in, custom, or a
## placeholder that keeps the data of a type this project does not define.
func node_scene(id: int) -> PackedScene:
	if id >= 0 and id < NodeScenes.size() and NodeScenes[id]:
		return NodeScenes[id]
	var custom := CustomNodes.scene(id)
	return custom if custom else CustomNodes.UnknownNodeScene


func init_add_menu(add_menu: PopupMenu) -> void:
	# clear if already existing items
	add_menu.clear()
	
	# add entries for built-in nodes, then for the project's custom nodes
	var ids := []
	for i in range(NodeScenes.size()):
		if i == 9: # Existing Named Signal nodes load as ordinary Signal nodes.
			continue
		ids.append(i)
	for i in CustomNodes.scene_paths().size():
		if CustomNodes.scene(CustomNodes.FIRST_ID + i):
			ids.append(CustomNodes.FIRST_ID + i)
	for i in ids:
		var scene_instance := node_scene(i).instantiate()
		var scene_name := scene_instance.name
		scene_instance.free()
		add_menu.add_item(scene_name, i)


func add_node(id: int, node_name := '', offset := cursor_pos) -> GraphElement:
	deselect_all_nodes()
	
	# create new node
	var new_node := node_scene(id).instantiate()
	new_node.position_offset = offset
	new_node.undo_redo = undo_redo
	new_node.selected = true
	selected_nodes.append(new_node)
	
	# set nodeId and add to graph
	new_node.name = (str(id)+'_1') if node_name == '' else node_name
	add_child(new_node, true)
	
	# connect signals
	connect_node_signals(new_node)
	
	# connect to node if requested
	if request_port > -1 and new_node.get_input_port_count() > 0:
		var prev_connection := get_connections(request_node, request_port)
		if prev_connection.size() > 0:
			disconnect_node(request_node, request_port, prev_connection[0]['to_node'], prev_connection[0]['to_port'])
		connect_node(request_node, request_port, new_node.name, 0)
	
	if id == 0: # start node
		add_to_starts(new_node.name)
		new_node.set_ID('START' + new_node.name.split('_')[1])
	# Optional node features are detected by method, so custom nodes can use them too.
	if new_node.has_method('set_character_variables'):
		new_node.set_character_variables(last_character_variables)
	if new_node.has_method('_on_characters_updated'):
		new_node._on_characters_updated(last_character_list)
	if new_node.has_method('set_registered_signals'):
		new_node.set_registered_signals(registered_signals)
	
	return new_node


func connect_node_signals(node: GraphElement) -> void:
	var id := int(node.name.split('_')[0])
	_connect_element_input(node)
	
	node.dragged.connect(_on_node_dragged.bind(node))
	node.modified.connect(_on_modified)
	
	if id == 0: # start node
		node.run_requested.connect(_on_run_requested.bind(node))
	if node.has_method('_on_characters_updated'):
		characters_updated.connect(node._on_characters_updated)
	if node.has_signal('disconnection_from_request'):
		node.disconnection_from_request.connect(_on_disconnection_from_request)
	if node.has_signal('connection_shift_request'):
		node.connection_shift_request.connect(_on_connection_shift_request)


func disconnect_node_signals(node: GraphElement) -> void:
	var id := int(node.name.split('_')[0])
	var input_callback := _on_graph_element_gui_input.bind(node)
	if node.gui_input.is_connected(input_callback):
		node.gui_input.disconnect(input_callback)
	
	node.dragged.disconnect(_on_node_dragged.bind(node))
	node.modified.disconnect(_on_modified)
	
	if id == 0: # start node
		node.run_requested.disconnect(_on_run_requested.bind(node))
	if node.has_method('_on_characters_updated') and characters_updated.is_connected(node._on_characters_updated):
		characters_updated.disconnect(node._on_characters_updated)
	if node.has_signal('disconnection_from_request') and node.disconnection_from_request.is_connected(_on_disconnection_from_request):
		node.disconnection_from_request.disconnect(_on_disconnection_from_request)
	if node.has_signal('connection_shift_request') and node.connection_shift_request.is_connected(_on_connection_shift_request):
		node.connection_shift_request.disconnect(_on_connection_shift_request)


func show_add_menu(pos: Vector2) -> void:
	# A right click on an unselected element targets that element. Preserve a
	# multi-selection when opening the menu over one of its members.
	if request_port < 0:
		var children := get_children()
		children.reverse()
		for node in children:
			if node is GraphElement and Rect2(node.position, node.size * zoom).has_point(pos):
				if not node.selected:
					_select_elements([node])
				break
	var empty := _selected_elements().is_empty()
	_context_selection = _selected_elements()
	for id in [EditCommand.COPY, EditCommand.CUT, EditCommand.DUPLICATE, EditCommand.DELETE]:
		popup_menu.set_item_disabled(popup_menu.get_item_index(id), empty)
	popup_menu.set_item_disabled(popup_menu.get_item_index(EditCommand.PASTE), not _has_clipboard_fragment())
	var pop_pos := pos + global_position + Vector2(get_window().position)
	cursor_pos = (pos + scroll_offset) / zoom
	popup_menu.popup(Rect2(pop_pos.x, pop_pos.y, popup_menu.size.x, popup_menu.size.y))


func deselect_all_nodes() -> void:
	for node in get_children():
		if node is GraphElement:
			node.selected = false
	selected_nodes.clear()


func get_connections(from_node: String, from_port := -1) -> Array:
	var found_connections := []
	for connection in get_connection_list():
		if connection['from_node'] == from_node:
			if from_port > -1:
				if connection['from_port'] == from_port:
					found_connections.append(connection)
			else:
				found_connections.append(connection)
	return found_connections


func add_to_starts(node_name: String) -> void:
	if not starts.has(node_name):
		starts.append(node_name)


func remove_from_starts(node_name: String) -> void:
	starts.erase(node_name)


func attach_node_to_group(element: StringName, frame: StringName) -> void:
	attach_graph_element_to_frame(element, frame)
	
	var frame_node: GraphFrame = get_node(NodePath(frame))
	frame_node.attach_node(element)
	
	var node: GraphElement = get_node(NodePath(element))
	if not is_instance_valid(node): return
	elif node.get_titlebar_hbox().has_node('DetachButton'): return
	var detach_button := Button.new()
	detach_button.icon = detach_icon
	detach_button.name = 'DetachButton'
	detach_button.flat = true
	node.get_titlebar_hbox().add_child(detach_button, true)
	detach_button.pressed.connect(
		_on_graph_elements_unlinked_to_frame_request.bind(element, frame)
	)


func detach_node_from_group(element: StringName, frame: StringName) -> void:
	detach_graph_element_from_frame(element)
	
	var frame_node: GraphFrame = get_node(NodePath(frame))
	if not frame_node.attached_nodes.has(element): return
	frame_node.detach_node(element)
	
	var node: GraphElement = get_node(NodePath(element))
	if not is_instance_valid(node): return
	var detach_button: Button = node.get_titlebar_hbox().get_node_or_null('DetachButton')
	if detach_button:
		# Remove immediately so undo can reattach in the same frame.
		detach_button.get_parent().remove_child(detach_button)
		detach_button.queue_free()


func update_slots_color(nodes: Array = get_children()) -> void:
	if not editor_settings: return
	
	const light_color := Color.WHITE
	const dark_color := Color.BLACK
	base_color = editor_settings.get_setting('interface/theme/base_color')
	base_color = light_color if base_color.v < 0.5 else dark_color
	
	for node in nodes:
		if not node is GraphNode: continue
		
		for i in range(node.get_child_count()):
			var enabled_left: bool = node.is_slot_enabled_left(i)
			var enabled_right: bool = node.is_slot_enabled_right(i)
			var color_left: Color = node.get_slot_color_left(i)
			if color_left.is_equal_approx(light_color) or color_left.is_equal_approx(dark_color): color_left = base_color
			var color_right: Color = node.get_slot_color_right(i)
			if color_right.is_equal_approx(light_color) or color_right.is_equal_approx(dark_color): color_right = base_color
			node.set_slot(i, enabled_left, 0, color_left, enabled_right, 0, color_right)
		
		if 'base_color' in node: node.base_color = base_color


func _on_add_menu_pressed(id: int) -> GraphElement:
	if id >= EditCommand.COPY:
		_run_edit_command(id, true)
		return null
	var group := _requested_group()
	if not undo_redo:
		var node := add_node(id)
		if group:
			attach_node_to_group(node.name, group.name)
		request_node = ''
		request_port = -1
		_on_modified()
		return node
	
	_on_modified()
	
	var prev_connection := get_connections(request_node, request_port)
	var new_node: GraphElement = add_node(id)
	var group_state := {}
	if group:
		group_state = {'offset': group.position_offset, 'size': group.size}
		attach_node_to_group(new_node.name, group.name)
	
	undo_redo.create_action('Add graph node')
	undo_redo.add_do_method(self, 'add_child', new_node)
	if id == 0:
		undo_redo.add_do_method(self, 'add_to_starts', new_node.name)
	undo_redo.add_do_method(self, 'connect_node_signals', new_node)
	undo_redo.add_do_reference(new_node)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	if request_port > -1:
		if prev_connection.size() > 0:
			undo_redo.add_do_method(self, 'disconnect_node', request_node, request_port, prev_connection[0]['to_node'], prev_connection[0]['to_port'])
			undo_redo.add_undo_method(self, 'connect_node', request_node, request_port, prev_connection[0]['to_node'], prev_connection[0]['to_port'])
		undo_redo.add_do_method(self, 'connect_node', request_node, request_port, new_node.name, 0)
		undo_redo.add_undo_method(self, 'disconnect_node', request_node, request_port, new_node.name, 0)
	if group:
		undo_redo.add_do_method(self, 'attach_node_to_group', new_node.name, group.name)
		undo_redo.add_undo_method(self, 'detach_node_from_group', new_node.name, group.name)
		undo_redo.add_undo_property(group, 'position_offset', group_state.offset)
		undo_redo.add_undo_property(group, 'size', group_state.size)
	undo_redo.add_undo_method(self, 'disconnect_node_signals', new_node)
	if id == 0:
		undo_redo.add_undo_method(self, 'remove_from_starts', new_node.name)
	undo_redo.add_undo_method(self, 'remove_child', new_node)
	undo_redo.add_undo_method(self, 'deselect_all_nodes')
	undo_redo.commit_action(false)
	
	request_node = ''
	request_port = -1
	
	# set slot colors
	update_slots_color([new_node])
	return new_node


# A node created from an output of a grouped node joins the same NodeGroup.
func _requested_group() -> GraphFrame:
	if request_port < 0 or request_node == '':
		return null
	return _group_of(request_node)


func _group_of(element: StringName) -> GraphFrame:
	for child in get_children():
		if child is GraphFrame and child.attached_nodes.has(element):
			return child
	return null


func _on_node_selected(node: GraphElement) -> void:
	if not selected_nodes.has(node):
		selected_nodes.append(node)


func _on_node_deselected(node: GraphElement) -> void:
	if selected_nodes.has(node):
		selected_nodes.erase(node)


func _on_node_dragged(from: Vector2, to: Vector2, node: GraphElement) -> void:
	if not undo_redo:
		cursor_pos = to
		return
	
	_on_modified()
	
	undo_redo.create_action('Drag node: ' + str(from) + '->' + str(to))
	undo_redo.add_do_property(node, 'position_offset', to)
	undo_redo.add_do_property(self, 'cursor_pos', to)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_property(self, 'cursor_pos', cursor_pos)
	undo_redo.add_undo_property(node, 'position_offset', from)
	undo_redo.commit_action(false)


func _handle_edit_shortcut(event: InputEventKey) -> bool:
	if not is_visible_in_tree() or not event.pressed or event.echo or popup_menu.visible:
		return false
	var focus := get_viewport().gui_get_focus_owner()
	if not focus or (focus != self and not is_ancestor_of(focus)):
		return false
	# Text controls own their clipboard, selection, Delete and undo shortcuts.
	if focus is LineEdit or focus is TextEdit:
		return false
	if event.alt_pressed or event.shift_pressed:
		return false
	var key := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if event.is_command_or_control_pressed():
		match key:
			KEY_C: _run_edit_command(EditCommand.COPY)
			KEY_X: _run_edit_command(EditCommand.CUT)
			KEY_V: _run_edit_command(EditCommand.PASTE)
			KEY_D: _run_edit_command(EditCommand.DUPLICATE)
			KEY_A: _run_edit_command(EditCommand.SELECT_ALL)
			_: return false
	elif key == KEY_DELETE:
		_run_edit_command(EditCommand.DELETE)
	else:
		return false
	return true


func _run_edit_command(command: int, from_menu := false) -> void:
	if from_menu and command in [EditCommand.COPY, EditCommand.CUT, EditCommand.DUPLICATE, EditCommand.DELETE] and not _context_selection.is_empty():
		_select_elements(_context_selection)
	match command:
		EditCommand.COPY: _on_copy_nodes_request()
		EditCommand.CUT:
			if _on_copy_nodes_request():
				_delete_elements(_selected_elements(), 'Cut dialogue fragment')
		EditCommand.PASTE: _on_paste_nodes_request(from_menu)
		EditCommand.DUPLICATE: _on_duplicate_nodes_request()
		EditCommand.DELETE: _on_delete_nodes_request([])
		EditCommand.SELECT_ALL:
			var elements := []
			for node in get_children():
				if node is GraphElement:
					elements.append(node)
			_select_elements(elements)
	if from_menu:
		_context_selection.clear()
		grab_focus()


func _selected_elements() -> Array:
	var result := []
	for node in get_children():
		if node is GraphElement and node.selected:
			result.append(node)
	return _expand_groups(result)


func _expand_groups(result: Array) -> Array:
	# A selected frame represents its contents, including nested frames.
	var index := 0
	while index < result.size():
		var node: GraphElement = result[index]
		if node is GraphFrame:
			for child_name in node.attached_nodes:
				var child := get_node_or_null(NodePath(child_name)) as GraphElement
				if child and not result.has(child):
					result.append(child)
		index += 1
	return result


func _select_elements(elements: Array) -> void:
	deselect_all_nodes()
	for node in elements:
		if is_instance_valid(node) and node.get_parent() == self:
			node.selected = true
			_on_node_selected(node)


func _selection_data() -> Dictionary:
	var elements := _selected_elements()
	if elements.is_empty():
		return {}
	var data := {'nodes': {}, 'connections': [], 'origin': elements[0].position_offset}
	for node in elements:
		data.origin = data.origin.min(node.position_offset)
		data.nodes[String(node.name)] = {
			'type': int(String(node.name).split('_')[0]),
			'offset': node.position_offset,
			'size': node.size,
			'data': node._to_dict(self).duplicate(true),
		}
	for connection in get_connection_list():
		if data.nodes.has(String(connection.from_node)) and data.nodes.has(String(connection.to_node)):
			data.connections.append(connection.duplicate())
	return data


func _on_copy_nodes_request() -> bool:
	var data := _selection_data()
	if data.is_empty():
		print('Ariadne Dialogue: nothing copied; select one or more nodes.')
		return false
	_clipboard_data = data
	_clipboard_revision += 1
	_paste_count = 0
	print('Ariadne Dialogue: copied %d node(s), %d internal connection(s).' % [data.nodes.size(), data.connections.size()])
	return true


func _has_clipboard_fragment() -> bool:
	return not _clipboard_data.is_empty()


func _on_paste_nodes_request(from_menu := false) -> void:
	if not _has_clipboard_fragment():
		print('Ariadne Dialogue: nothing to paste; copy dialogue nodes first.')
		return
	if _last_paste_revision != _clipboard_revision:
		_last_paste_revision = _clipboard_revision
		_paste_count = 0
	var local_mouse := get_local_mouse_position()
	var target := (local_mouse + scroll_offset) / zoom
	if from_menu:
		target = cursor_pos
	elif not Rect2(Vector2.ZERO, size).has_point(local_mouse):
		target = (size * 0.5 + scroll_offset) / zoom
	if snapping_enabled:
		target = target.snapped(Vector2.ONE * snapping_distance)
	_paste_data(_clipboard_data, target + _duplicate_offset * _paste_count, 'Paste dialogue fragment')
	_paste_count += 1
	print('Ariadne Dialogue: pasted %d node(s), %d internal connection(s).' % [_clipboard_data.nodes.size(), _clipboard_data.connections.size()])


func _unique_start_id(base: String, current: GraphElement) -> String:
	var used := []
	for node_name in starts:
		var node := get_node_or_null(NodePath(node_name))
		if node and node != current:
			used.append(node.start_id)
	var candidate := base if not base.is_empty() else 'START'
	var suffix := 2
	while used.has(candidate):
		candidate = '%s_%d' % [base if not base.is_empty() else 'START', suffix]
		suffix += 1
	return candidate


func _paste_data(data: Dictionary, target: Vector2, action_name: String) -> void:
	if data.is_empty():
		return
	var previous_selection := _selected_elements()
	var clones := []
	var names := {}
	request_node = ''
	request_port = -1
	_clear_connection_preview()
	for old_name in data.nodes:
		var entry: Dictionary = data.nodes[old_name]
		var node := add_node(entry.type, '', entry.offset - data.origin + target)
		var properties: Dictionary = entry.data.duplicate(true)
		# Attach only to copied frames after every new name is known.
		if node is GraphFrame:
			properties.attached_nodes = [] as Array[StringName]
		node._from_dict(properties)
		node.size = entry.size
		if entry.type == 0:
			node.set_ID(_unique_start_id(node.start_id, node))
		names[old_name] = node
		clones.append(node)
	for connection in data.connections:
		connect_node(names[String(connection.from_node)].name, connection.from_port, names[String(connection.to_node)].name, connection.to_port)
	for old_name in data.nodes:
		var node: GraphElement = names[old_name]
		if node is GraphFrame:
			for child_name in data.nodes[old_name].data.attached_nodes:
				if names.has(String(child_name)):
					attach_node_to_group(names[String(child_name)].name, node.name)
	_select_elements(clones)
	update_slots_color(clones)
	_on_modified()
	if undo_redo:
		var fragment := _capture_fragment(clones)
		undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, self)
		undo_redo.add_do_method(self, '_restore_fragment', fragment, clones)
		undo_redo.add_undo_method(self, '_remove_fragment', fragment, previous_selection)
		for node in clones:
			undo_redo.add_do_reference(node)
		undo_redo.commit_action(false)


func _on_duplicate_nodes_request() -> void:
	var data := _selection_data()
	if not data.is_empty():
		_paste_data(data, data.origin + _duplicate_offset, 'Duplicate dialogue fragment')


# Capture external wires and frame memberships too: deleting a fragment must
# restore its boundary connections in one undo step.
func _capture_fragment(elements: Array) -> Dictionary:
	var fragment := {'nodes': elements.duplicate(), 'connections': [], 'attachments': [], 'frames': {}}
	var names := []
	for node in elements:
		names.append(node.name)
	for connection in get_connection_list():
		if names.has(connection.from_node) or names.has(connection.to_node):
			fragment.connections.append(connection.duplicate())
	for frame in get_children():
		if not frame is GraphFrame:
			continue
		for child_name in frame.attached_nodes:
			if names.has(frame.name) or names.has(child_name):
				fragment.attachments.append({'element': child_name, 'frame': frame.name})
				fragment.frames[frame.name] = {'offset': frame.position_offset, 'size': frame.size}
	return fragment


func _remove_fragment(fragment: Dictionary, selection: Array) -> void:
	_clear_connection_preview()
	deselect_all_nodes()
	for attachment in fragment.attachments:
		detach_node_from_group(attachment.element, attachment.frame)
	for connection in fragment.connections:
		disconnect_node(connection.from_node, connection.from_port, connection.to_node, connection.to_port)
	for node in fragment.nodes:
		disconnect_node_signals(node)
		remove_from_starts(node.name)
		remove_child(node)
	_select_elements(selection)
	_on_modified()


func _restore_fragment(fragment: Dictionary, selection: Array) -> void:
	for node in fragment.nodes:
		add_child(node)
		connect_node_signals(node)
		if int(String(node.name).split('_')[0]) == 0:
			add_to_starts(node.name)
	for connection in fragment.connections:
		connect_node(connection.from_node, connection.from_port, connection.to_node, connection.to_port)
	for attachment in fragment.attachments:
		attach_node_to_group(attachment.element, attachment.frame)
	for frame_name in fragment.frames:
		var frame: GraphFrame = get_node(NodePath(frame_name))
		frame.position_offset = fragment.frames[frame_name].offset
		frame.size = fragment.frames[frame_name].size
	update_slots_color(fragment.nodes)
	_select_elements(selection)
	_on_modified()


func _delete_elements(elements: Array, action_name := 'Delete dialogue fragment') -> void:
	if elements.is_empty():
		return
	var fragment := _capture_fragment(elements)
	if undo_redo:
		undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, self)
		undo_redo.add_do_method(self, '_remove_fragment', fragment, [])
		undo_redo.add_undo_method(self, '_restore_fragment', fragment, elements)
		for node in elements:
			undo_redo.add_undo_reference(node)
		undo_redo.commit_action()
	else:
		_remove_fragment(fragment, [])
		for node in elements:
			node.queue_free()


func _on_delete_nodes_request(nodes: Array) -> void:
	var elements := []
	for node_name in nodes:
		var node := get_node_or_null(NodePath(node_name)) as GraphElement
		if node:
			elements.append(node)
	_delete_elements(_expand_groups(elements) if not elements.is_empty() else _selected_elements())


func _on_connection_to_empty(from_node: String, from_port: int, release_position :Vector2) -> void:
	var source := get_node_or_null(NodePath(from_node)) as GraphNode
	if source and get_connections(from_node, from_port).is_empty():
		var output_position: Vector2 = get_global_transform().affine_inverse() * (source.get_global_transform() * source.get_output_port_position(from_port))
		if release_position.distance_to(output_position) <= 20.0:
			_create_connected_copy(from_node, from_port)
			return
	request_node = from_node
	request_port = from_port
	show_add_menu(release_position)


func _on_connection_request(from_node: String, from_port: int, to_node: String, to_port: int) -> void:
	if not undo_redo:
		var prev_connection := get_connections(from_node, from_port)
		if prev_connection.size() > 0:
			disconnect_node(from_node, from_port, prev_connection[0]['to_node'], prev_connection[0]['to_port'])
		connect_node(from_node, from_port, to_node, to_port)
		return
	
	# find previous connection (if any)
	var prev_connection := get_connections(from_node, from_port)
	
	undo_redo.create_action('Connect nodes')
	if prev_connection.size() > 0:
		undo_redo.add_do_method(self, 'disconnect_node', from_node, from_port, prev_connection[0]['to_node'], prev_connection[0]['to_port'])
	undo_redo.add_do_method(self, 'connect_node', from_node, from_port, to_node, to_port)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_method(self, 'disconnect_node', from_node, from_port, to_node, to_port)
	if prev_connection.size() > 0:
		undo_redo.add_undo_method(self, 'connect_node', from_node, from_port, prev_connection[0]['to_node'], prev_connection[0]['to_port'])
	undo_redo.commit_action()


func _on_disconnection_request(from_node: String, from_port: int, to_node: String, to_port: int) -> void:
	if not undo_redo:
		disconnect_node(from_node, from_port, to_node, to_port)
		_on_modified()
		return
	
	undo_redo.create_action('Disconnect nodes')
	undo_redo.add_do_method(self, 'disconnect_node', from_node, from_port, to_node, to_port)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_method(self, 'connect_node', from_node, from_port, to_node, to_port)
	undo_redo.commit_action()


func _on_disconnection_from_request(from_node: String, from_port: int) -> void:
	if not undo_redo: return
	
	var connections := get_connections(from_node, from_port)
	
	undo_redo.create_action('Disconnect nodes')
	for conn in connections:
		undo_redo.add_do_method(self, 'disconnect_node', from_node, from_port, conn['to_node'], conn['to_port'])
		undo_redo.add_do_method(self, '_on_modified')
		undo_redo.add_undo_method(self, '_on_modified')
		undo_redo.add_undo_method(self, 'connect_node', from_node, from_port, conn['to_node'], conn['to_port'])
	undo_redo.commit_action()


func _on_connection_shift_request(from_node: String, old_port: int, new_port: int) -> void:
	var connections := get_connections(from_node, old_port)
	
	if connections.size() == 0: return
	
	disconnect_node(from_node, old_port, connections[0]['to_node'], connections[0]['to_port'])
	connect_node(from_node, new_port, connections[0]['to_node'], connections[0]['to_port'])


func _on_characters_updated(character_list: Array[AriadneCharacter]) -> void:
	if not is_inside_tree(): return
	
	last_character_list = character_list
	characters_updated.emit(character_list)


func _on_signals_updated(definitions: Array[AriadneDialogueSignal]) -> void:
	registered_signals = definitions.duplicate()
	for node in get_children():
		if node.has_method('set_registered_signals'):
			node.set_registered_signals(registered_signals)


func _on_run_requested(node: GraphElement) -> void:
	var idx := starts.find(node.name)
	if idx == -1: return
	
	run_requested.emit(idx)


func _on_modified() -> void:
	for node in get_children():
		if node.has_method("ensure_spare_output"):
			node.ensure_spare_output(self)
	modified.emit()


func _on_graph_elements_linked_to_frame_request(elements: Array, frame: StringName) -> void:
	if not undo_redo:
		for element_name: StringName in elements:
			attach_node_to_group(element_name, frame)
		return
	
	undo_redo.create_action('Attach to NodeGroup')
	for element_name: StringName in elements:
		undo_redo.add_do_method(self, 'attach_node_to_group', element_name, frame)
		undo_redo.add_do_method(self, '_on_modified')
		undo_redo.add_undo_method(self, '_on_modified')
		undo_redo.add_undo_method(self, 'detach_node_from_group', element_name, frame)
	undo_redo.commit_action()


func _on_graph_elements_unlinked_to_frame_request(element: StringName, frame: StringName) -> void:
	if not undo_redo:
		detach_node_from_group(element, frame)
		return
	
	undo_redo.create_action('Detach from NodeGroup')
	undo_redo.add_do_method(self, 'detach_node_from_group', element, frame)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_method(self, 'attach_node_to_group', element, frame)
	undo_redo.commit_action()

func _on_character_variables_updated(names: Array[String]) -> void:
	last_character_variables = names.duplicate()
	for node in get_children():
		if node.has_method('set_character_variables'):
			node.set_character_variables(last_character_variables)
