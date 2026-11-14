@tool
extends GraphEdit


signal modified
signal characters_updated(character_list: Array[CelestCharacter])
signal run_requested(start_node_idx: int)

@export var NodeScenes: Array[PackedScene] = [
	preload('res://addons/celest_dialogue_nodes/nodes/StartNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/DialogueNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/CommentNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/SignalNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/SetNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/ConditionNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/NestNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/ForkNode.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/GraphFrame.tscn'),
	preload('res://addons/celest_dialogue_nodes/nodes/SignalNode.tscn'), # Legacy node ID 9.
	preload('res://addons/celest_dialogue_nodes/nodes/ResponseNode.tscn')
]
@export var detach_icon: Texture2D = preload('res://addons/celest_dialogue_nodes/icons/ExternalLink.svg')

@onready var popup_menu := $PopupMenu
@onready var connection_preview := $ConnectionPreview

const _duplicate_offset := Vector2(20, 20)
const DIALOGUE_NODE_TYPE := 1
const ADD_PORT_ICON := preload('res://addons/celest_dialogue_nodes/icons/AddConnection.svg')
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
var last_character_list: Array[CelestCharacter] = []
var registered_signals: Array[CelestDialogueSignal] = []

var editor_settings: EditorSettings
var base_color: Color

func _ready() -> void:
	init_add_menu(popup_menu)
	
	if not Engine.is_editor_hint(): return
	editor_settings = EditorInterface.get_editor_settings()
	editor_settings.settings_changed.connect(update_slots_color)


func _process(delta: float) -> void:
	port_icon_timer += delta
	if port_icon_timer < 0.1:
		return
	port_icon_timer = 0.0
	_refresh_output_icons()

func _refresh_output_icons() -> void:
	for node in get_children():
		if not node is GraphNode:
			continue
		_balance_branch_outputs(node)
		_center_input_port(node)
		for port in node.get_output_port_count():
			var slot: int = node.get_output_port_slot(port)
			var icon: Texture2D = ADD_PORT_ICON if get_connections(node.name, port).is_empty() else null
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
	var sample: GraphNode = NodeScenes[node_type].instantiate()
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
		var sample: GraphNode = NodeScenes[node_type].instantiate()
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


func get_data() -> CelestDialogueData:
	var data := CelestDialogueData.new()
	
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


func load_data(data: CelestDialogueData) -> void:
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
	
	# add start nodes and their trees
	for node_name in data.starts.values():
		var offset: Vector2 = data.nodes[node_name]['offset']
		var start_node: GraphNode = add_node(0, node_name, offset)
		start_node.data_to_tree(self, data)
		request_node = ''
		request_port = -1
	
	# add strays
	var helper = NodeScenes[0].instantiate()
	for node_name in data.strays:
		if not has_node(NodePath(node_name)):
			helper.data_to_tree(self, data, node_name)
	helper.free()
	request_node = ''
	request_port = -1
	
	update_slots_color()
	
	# call after loading hooks for nodes
	for node in get_children():
		if node.has_method('_after_loaded'):
			node._after_loaded(self)


func init_add_menu(add_menu: PopupMenu) -> void:
	# clear if already existing items
	add_menu.clear()
	
	# add entries for nodes in the nodes list
	for i in range(NodeScenes.size()):
		if i == 9: # Existing Named Signal nodes load as ordinary Signal nodes.
			continue
		var scene_instance := NodeScenes[i].instantiate()
		var scene_name := scene_instance.name
		scene_instance.queue_free()
		add_menu.add_item(scene_name, i)


func add_node(id: int, node_name := '', offset := cursor_pos) -> GraphElement:
	deselect_all_nodes()
	
	# create new node
	var new_node := NodeScenes[id].instantiate()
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
	
	match id:
		0: # start node
			add_to_starts(new_node.name)
			new_node.set_ID('START' + new_node.name.split('_')[1])
		1: # dialogue node
			new_node._on_characters_updated(last_character_list)
		3, 9:
			new_node.set_registered_signals(registered_signals)
	
	return new_node


func connect_node_signals(node: GraphElement) -> void:
	var id := int(node.name.split('_')[0])
	
	node.dragged.connect(_on_node_dragged.bind(node))
	node.modified.connect(_on_modified)
	
	match id:
		0: # start node
			node.run_requested.connect(_on_run_requested.bind(node))
		1: # dialogue node
			characters_updated.connect(node._on_characters_updated)
			node.disconnection_from_request.connect(_on_disconnection_from_request)
			node.connection_shift_request.connect(_on_connection_shift_request)
		7, 10: # fork and response nodes
			node.disconnection_from_request.connect(_on_disconnection_from_request)
			node.connection_shift_request.connect(_on_connection_shift_request)


func disconnect_node_signals(node: GraphElement) -> void:
	var id := int(node.name.split('_')[0])
	
	node.dragged.disconnect(_on_node_dragged.bind(node))
	node.modified.disconnect(_on_modified)
	
	match id:
		0: # start node
			node.run_requested.disconnect(_on_run_requested.bind(node))
		1: # dialogue node
			characters_updated.disconnect(node._on_characters_updated)
			node.disconnection_from_request.disconnect(_on_disconnection_from_request)
			node.connection_shift_request.disconnect(_on_connection_shift_request)
		7, 10: # fork and response nodes
			node.disconnection_from_request.disconnect(_on_disconnection_from_request)
			node.connection_shift_request.disconnect(_on_connection_shift_request)


func show_add_menu(pos: Vector2) -> void:
	var pop_pos := pos + global_position + Vector2(get_window().position)
	popup_menu.popup(Rect2(pop_pos.x, pop_pos.y, popup_menu.size.x, popup_menu.size.y))
	cursor_pos = (pos + scroll_offset) / zoom


func deselect_all_nodes() -> void:
	for node in selected_nodes:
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


func attach_node_to_frame(element: StringName, frame: StringName) -> void:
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


func detach_node_from_frame(element: StringName, frame: StringName) -> void:
	detach_graph_element_from_frame(element)
	
	var frame_node: GraphFrame = get_node(NodePath(frame))
	if not frame_node.attached_nodes.has(element): return
	frame_node.detach_node(element)
	
	var node: GraphElement = get_node(NodePath(element))
	if not is_instance_valid(node): return
	var detach_button: Button = node.get_titlebar_hbox().get_node('DetachButton')
	detach_button.pressed.disconnect(_on_graph_elements_unlinked_to_frame_request)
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
	if not undo_redo:
		var node := add_node(id)
		request_node = ''
		request_port = -1
		_on_modified()
		return node
	
	_on_modified()
	
	var prev_connection := get_connections(request_node, request_port)
	var new_node: GraphElement = add_node(id)
	
	undo_redo.create_action('Add graph node')
	undo_redo.add_do_method(self, 'add_child', new_node)
	if id == 0:
		undo_redo.add_do_method(self, 'add_to_starts', new_node.name)
	elif id == 8:
		undo_redo.add_do_method(self, 'add_to_frames', new_node.name)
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
	undo_redo.add_undo_method(self, 'disconnect_node_signals', new_node)
	if id == 0:
		undo_redo.add_undo_method(self, 'remove_from_starts', new_node.name)
	elif id == 8:
		undo_redo.add_undo_method(self, 'remove_from_frames', new_node.name)
	undo_redo.add_undo_method(self, 'remove_child', new_node)
	undo_redo.add_undo_method(self, 'deselect_all_nodes')
	undo_redo.commit_action(false)
	
	request_node = ''
	request_port = -1
	
	# set slot colors
	update_slots_color([new_node])
	return new_node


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


func _on_duplicate_nodes_request() -> void:
	if selected_nodes.size() == 0: return
	
	var nodes_to_duplicate := selected_nodes.duplicate()
	var duplicated_nodes := []
	
	for node in nodes_to_duplicate:
		var clone_id := int(node.name.split('_')[0])
		var clone_node: GraphElement = add_node(clone_id)
		clone_node._from_dict(node._to_dict(self))
		clone_node.position_offset = node.position_offset + _duplicate_offset
		if clone_id == 1:
			clone_node._on_characters_updated(last_character_list)
		duplicated_nodes.append(clone_node)
	
	update_slots_color(duplicated_nodes)
	_on_modified()
	
	if not undo_redo:
		return
	
	# create undo_redo history
	undo_redo.create_action('Duplicate node(s)')
	selected_nodes = nodes_to_duplicate
	deselect_all_nodes()
	for node in duplicated_nodes:
		var id := int(node.name.split('_')[0])
		node.selected = true
		_on_node_selected(node)
		undo_redo.add_do_method(self, 'add_child', node)
		if id == 0:
			undo_redo.add_do_method(self, 'add_to_starts', node.name)
		undo_redo.add_do_method(self, 'connect_node_signals', node)
		undo_redo.add_do_reference(node)
		undo_redo.add_do_method(self, '_on_modified')
		undo_redo.add_undo_method(self, '_on_modified')
		undo_redo.add_undo_method(self, 'disconnect_node_signals', node)
		if id == 0:
			undo_redo.add_undo_method(self, 'remove_from_starts', node.name)
		undo_redo.add_undo_method(self, 'remove_child', node)
		undo_redo.add_undo_method(self, 'deselect_all_nodes')
	
	undo_redo.commit_action(false)


func _on_delete_nodes_request(_nodes) -> void:
	if not undo_redo:
		for node in selected_nodes:
			remove_child(node)
			node.queue_free()
			for connection in get_connection_list():
				if connection['from_node'] == node.name or connection['to_node'] == node.name:
					disconnect_node(connection['from_node'], connection['from_port'], connection['to_node'], connection['to_port'])
		deselect_all_nodes()
		return
	
	# detach nodes from frames (if any)
	for node: GraphElement in selected_nodes:
		var titlebar: HBoxContainer = node.get_titlebar_hbox()
		if not titlebar.has_node('DetachButton'): continue
		var detach_button: Button = titlebar.get_node('DetachButton')
		if is_instance_valid(detach_button):
			detach_button.pressed.emit()
	
	# delete nodes
	undo_redo.create_action('Delete node(s)')
	for node: GraphElement in selected_nodes:
		var id := int(node.name.split('_')[0])
		var connections := []
		
		for connection in get_connection_list():
			if connection['from_node'] == node.name or connection['to_node'] == node.name:
				connections.append(connection)
		
		for conn in connections:
			undo_redo.add_do_method(self, 'disconnect_node', conn['from_node'], conn['from_port'], conn['to_node'], conn['to_port'])
		undo_redo.add_do_method(self, 'disconnect_node_signals', node)
		if id == 0:
			undo_redo.add_do_method(self, 'remove_from_starts', node.name)
		elif id == 8:
			for element in node.attached_nodes:
				undo_redo.add_do_method(self, 'detach_node_from_frame', element, node.name)
		undo_redo.add_do_method(self, 'remove_child', node)
		undo_redo.add_do_method(self, '_on_modified')
		undo_redo.add_undo_method(self, '_on_modified')
		undo_redo.add_undo_method(self, 'add_child', node)
		if id == 0:
			undo_redo.add_undo_method(self, 'add_to_starts', node.name)
		elif id == 8:
			for element in node.attached_nodes:
				undo_redo.add_undo_method(self, 'attach_node_to_frame', element, node.name)
		undo_redo.add_undo_method(self, 'connect_node_signals', node)
		for conn in connections:
			undo_redo.add_undo_method(self, 'connect_node', conn['from_node'], conn['from_port'], conn['to_node'], conn['to_port'])
		undo_redo.add_undo_reference(node)
	undo_redo.commit_action()
	deselect_all_nodes()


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


func _on_characters_updated(character_list: Array[CelestCharacter]) -> void:
	if not is_inside_tree(): return
	
	last_character_list = character_list
	characters_updated.emit(character_list)


func _on_signals_updated(definitions: Array[CelestDialogueSignal]) -> void:
	registered_signals = definitions.duplicate()
	for node in get_children():
		if node.has_method('set_registered_signals'):
			node.set_registered_signals(registered_signals)


func _on_run_requested(node: GraphElement) -> void:
	var idx := starts.find(node.name)
	if idx == -1: return
	
	run_requested.emit(idx)


func _on_modified() -> void:
	modified.emit()


func _on_graph_elements_linked_to_frame_request(elements: Array, frame: StringName) -> void:
	if not undo_redo:
		for element_name: StringName in elements:
			attach_node_to_frame(element_name, frame)
		return
	
	undo_redo.create_action('Attach to frame')
	for element_name: StringName in elements:
		undo_redo.add_do_method(self, 'attach_node_to_frame', element_name, frame)
		undo_redo.add_do_method(self, '_on_modified')
		undo_redo.add_undo_method(self, '_on_modified')
		undo_redo.add_undo_method(self, 'detach_node_from_frame', element_name, frame)
	undo_redo.commit_action()


func _on_graph_elements_unlinked_to_frame_request(element: StringName, frame: StringName) -> void:
	if not undo_redo:
		detach_node_from_frame(element, frame)
		return
	
	undo_redo.create_action('Detach from frame')
	undo_redo.add_do_method(self, 'detach_node_from_frame', element, frame)
	undo_redo.add_do_method(self, '_on_modified')
	undo_redo.add_undo_method(self, '_on_modified')
	undo_redo.add_undo_method(self, 'attach_node_to_frame', element, frame)
	undo_redo.commit_action()
