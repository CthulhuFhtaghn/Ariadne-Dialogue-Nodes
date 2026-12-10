extends SceneTree
func _initialize(): call_deferred("test")
func test():
 var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
 root.add_child(graph)
 for id in [1,3,4,5,6,7,9]:
  var n = graph.add_node(id)
  await process_frame
  graph._refresh_output_icons()
  var left = n.get_input_port_position(0)
  print("NODE %d input %s height %f" % [id,left,n.size.y])
  assert(n.get_input_port_count() == 1)
  if id in [1,3,4,6,9]:
   var right = n.get_output_port_position(0)
   assert(abs(left.y - right.y) < 1)
   assert(abs(left.y - n.size.y / 2.0) < 20.0)
 graph.queue_free()
 print("ARIADNE PORT CENTER TEST PASSED")
 quit()
