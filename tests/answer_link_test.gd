extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
	root.add_child(graph)
	var source = graph.add_node(1)
	var target = graph.add_node(1)
	graph.connect_node(source.name, 0, target.name, 0)
	var response = graph.add_node(10)
	graph.disconnect_node(source.name, 0, target.name, 0)
	graph.connect_node(source.name, 0, response.name, 0)
	response._from_dict({'options': {0: {'text': 'Yes', 'link': target.name, 'condition': []}}})
	graph.connect_node(response.name, 0, target.name, 0)
	await process_frame
	assert(source.get_output_port_count() == 1)
	var data: AriadneDialogueData = graph.get_data()
	assert(not data.nodes[source.name].has('options'))
	assert(data.nodes[source.name].link == response.name)
	assert(data.nodes[response.name].options[0].link == target.name)
	graph.load_data(data)
	assert(graph.get_connection_list().size() == 2)
	print("ARIADNE ANSWER LINK TEST PASSED")
	graph.queue_free()
	quit()
