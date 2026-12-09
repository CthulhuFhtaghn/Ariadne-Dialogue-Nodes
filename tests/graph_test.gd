extends SceneTree
func _initialize(): call_deferred("test")
func test():
 var g = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
 root.add_child(g)
 g.load_data(AriadneDialogueData.new())
 var a = g.add_node(1)
 await process_frame
 var pos: Vector2 = g.get_global_transform().affine_inverse() * (a.get_global_transform() * a.get_output_port_position(0))
 g._on_connection_to_empty(a.name, 0, pos)
 assert(g.get_connection_list().size() == 1)
 var data = g.get_data()
 g.load_data(data)
 assert(g.get_connection_list().size() == 1)
 assert(not g.get_data().nodes["1_1"].has("options"))
 print("ARIADNE SAVE TEST PASSED")
 g.queue_free()
 quit()
