extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var graph = load("res://addons/celest_dialogue_nodes/editor/Graph.tscn").instantiate()
	root.add_child(graph)
	var source = graph.add_node(1)
	var target = graph.add_node(1)
	graph.connect_node(source.name, 0, target.name, 0)
	source._on_add_option_pressed()
	await process_frame
	assert(source.get_output_port_count() == 1)
	assert(graph.get_connection_list().size() == 1)
	source.options[0].set_text("Yes")
	source.update_slots()
	await process_frame
	var data: CelestDialogueData = graph.get_data()
	assert(data.nodes[source.name].options[0].link == target.name)
	graph.load_data(data)
	assert(graph.get_connection_list().size() == 1)
	print("CELEST ANSWER LINK TEST PASSED")
	graph.queue_free()
	quit()
