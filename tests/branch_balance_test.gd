extends SceneTree
func _initialize(): call_deferred("run")
func run():
	var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
	root.add_child(graph)
	for id in [5, 7]:
		var node = graph.add_node(id)
		if id == 7:
			node._on_add_button_pressed()
			node._on_add_button_pressed()
		for i in 6:
			await process_frame
			graph._refresh_output_icons()
		var first = node.get_output_port_position(0).y
		var last = node.get_output_port_position(node.get_output_port_count()-1).y
		print("balance ",id," size ",node.size.y," first ",first," last ",last," padding ",node.get_node("PortBalance").size.y)
		assert(abs((first + last)/2-node.size.y/2) < 2)
		if id == 7:
			assert(node.forks.size()==2)
			assert(node.get_output_port_count()==3)
			for port in 3:
				graph._create_connected_copy(node.name, port)
			assert(graph.get_connections(node.name).size()==3)
			var data = graph.get_data()
			graph.load_data(data)
			assert(graph.get_connections(node.name).size()==3)
	graph.queue_free()
	print("ARIADNE BRANCH BALANCE TEST PASSED")
	quit()
