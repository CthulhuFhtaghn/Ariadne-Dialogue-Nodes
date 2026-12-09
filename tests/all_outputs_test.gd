extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	for id in [0, 1, 3, 4, 5, 6, 7, 9]:
		var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
		root.add_child(graph)
		var source = graph.add_node(id)
		await process_frame
		var output_count: int = source.get_output_port_count()
		assert(output_count > 0)
		for port in output_count:
			graph._create_connected_copy(source.name, port)
			assert(graph.get_connections(source.name, port).size() == 1)
			var link: Dictionary = graph.get_connections(source.name, port)[0]
			var target = graph.get_node(NodePath(link.to_node))
			# Every free output creates a Dialogue node.
			assert(target.name.begins_with(str(graph.DIALOGUE_NODE_TYPE) + "_"))
		var data: AriadneDialogueData = graph.get_data()
		assert(not data.nodes.is_empty())
		graph.queue_free()
		await process_frame
	print("ARIADNE ALL OUTPUT TYPES PASSED")
	quit()
