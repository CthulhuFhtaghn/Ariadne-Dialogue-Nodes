@tool
extends EditorPlugin


func _enter_tree() -> void:
	call_deferred('_run')


func _key(viewport: Viewport, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.ctrl_pressed = true
	event.pressed = true
	viewport.push_input(event)
	event = event.duplicate()
	event.pressed = false
	viewport.push_input(event)


func _click(viewport: Viewport, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	viewport.push_input(motion)
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	viewport.push_input(event)
	event = event.duplicate()
	event.pressed = false
	viewport.push_input(event)


func _run() -> void:
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().create_timer(15.0).timeout.connect(func(): get_tree().quit(1))
	# Keep editor startup dialogs from intercepting the test's input events.
	var root := SubViewport.new()
	root.size = Vector2i(1000, 600)
	get_tree().root.add_child(root)
	var graph = load('res://addons/ariadne_dialogue_nodes/editor/Graph.tscn').instantiate()
	root.add_child(graph)
	graph.set_anchors_preset(Control.PRESET_TOP_LEFT)
	graph.size = Vector2(1000, 600)
	var source = graph.add_node(1, '', Vector2(100, 100))
	source.set_dialogue_text('Input pipeline fragment')
	var previous_focus := LineEdit.new()
	root.add_child(previous_focus)
	previous_focus.position = Vector2(10, 10)
	previous_focus.size = Vector2(200, 30)
	for step in 6:
		await get_tree().process_frame
	previous_focus.grab_focus()
	assert(root.gui_get_focus_owner() == previous_focus)
	# Route real mouse/key events through the viewport, without manually
	# grabbing graph focus or calling its shortcut handler.
	var title_point: Vector2 = source.get_global_transform_with_canvas() * Vector2(80, 10)
	graph.deselect_all_nodes()
	_click(root, title_point)
	await get_tree().process_frame
	assert(source.selected)
	assert(root.gui_get_focus_owner() == graph)
	_key(root, KEY_C)
	_key(root, KEY_V)
	await get_tree().process_frame
	assert(graph.selected_nodes.size() == 1)
	var clone: GraphNode = graph.selected_nodes[0]
	assert(clone != source)
	assert(clone.dialogue.text == 'Input pipeline fragment')
	# Text fields retain their native shortcuts instead of selecting the graph.
	clone.dialogue.grab_focus()
	var graph_nodes := 0
	for child in graph.get_children():
		if child is GraphElement:
			graph_nodes += 1
	assert(graph_nodes == 2)
	_key(root, KEY_A)
	await get_tree().process_frame
	assert(graph.selected_nodes.size() == 1)
	assert(clone.dialogue.has_selection())
	var after_text_paste := 0
	for child in graph.get_children():
		if child is GraphElement:
			after_text_paste += 1
	assert(after_text_paste == graph_nodes)
	# Test the actual PopupMenu signal connection as well.
	graph._context_selection = [source]
	graph.deselect_all_nodes()
	graph.popup_menu.id_pressed.emit(graph.EditCommand.COPY)
	graph.popup_menu.id_pressed.emit(graph.EditCommand.PASTE)
	await get_tree().process_frame
	assert(graph.selected_nodes[0].dialogue.text == 'Input pipeline fragment')
	# Tool controls must also work through GUI events when editor input routing
	# skips the graph's global _input callback.
	graph.set_process_input(false)
	source.position_offset = Vector2(600, 350)
	graph.deselect_all_nodes()
	previous_focus.grab_focus()
	for step in 2:
		await get_tree().process_frame
	title_point = source.get_global_transform_with_canvas() * Vector2(80, 10)
	_click(root, title_point)
	assert(source.selected and root.gui_get_focus_owner() == graph)
	_key(root, KEY_C)
	_key(root, KEY_V)
	await get_tree().process_frame
	var final_count := 0
	for child in graph.get_children():
		if child is GraphElement:
			final_count += 1
	assert(final_count == 4)
	graph.queue_free()
	previous_focus.queue_free()
	await get_tree().process_frame
	root.queue_free()
	print('ARIADNE CLIPBOARD INPUT TEST PASSED')
	if OS.has_environment('ARIADNE_TEST_EXIT'):
		get_tree().quit()
