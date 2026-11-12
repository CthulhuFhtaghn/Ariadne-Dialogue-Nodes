extends SceneTree

func _initialize() -> void:
	call_deferred("test")

func test() -> void:
	var editor = load("res://addons/celest_dialogue_nodes/Editor.tscn").instantiate()
	root.add_child(editor)
	var panel = editor.get_node("Main/Workspace/SidePanel/Data/Characters")
	var first := CelestCharacter.new()
	first.name = "Alice"
	var second := CelestCharacter.new()
	second.name = "Bea"
	assert(ResourceSaver.save(first, "user://celest_first.tres") == OK)
	assert(ResourceSaver.save(second, "user://celest_second.tres") == OK)
	panel._on_files_selected(PackedStringArray(["user://celest_first.tres", "user://celest_second.tres"]))
	assert(panel.get_data().size() == 2)
	first = panel.get_data()[0]
	second = panel.get_data()[1]
	var graph = load("res://addons/celest_dialogue_nodes/editor/Graph.tscn").instantiate()
	root.add_child(graph)
	graph._on_characters_updated(panel.get_data())
	var node = graph.add_node(1)
	node._on_speaker_selected(2)
	assert(node.cur_speaker == second)
	var reversed: Array[CelestCharacter] = [second, first]
	graph._on_characters_updated(reversed)
	assert(node.cur_speaker == second)
	assert(node.speaker.selected == 1)
	var data: CelestDialogueData = graph.get_data()
	data.characters = reversed
	assert(ResourceSaver.save(data, "user://celest_characters_dialogue.tres") == OK)
	var loaded = ResourceLoader.load("user://celest_characters_dialogue.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	assert(loaded.nodes["1_1"].speaker.resource_path == second.resource_path)
	var parser := CelestDialogueParser.new()
	parser.set_data(loaded)
	var displayed: Array = []
	parser.dialogue_processed.connect(func(speaker, _text, _options): displayed.append(speaker))
	parser._process_dialogue(loaded.nodes["1_1"])
	assert(displayed.size() == 1 and displayed[0].resource_path == second.resource_path)
	parser.free()
	var reduced: Array[CelestCharacter] = [first]
	graph._on_characters_updated(reduced)
	assert(node.cur_speaker == second)
	assert(node.speaker.get_item_text(node.speaker.selected) == "Bea")
	print("CELEST CHARACTER RESOURCES TEST PASSED")
	editor.queue_free()
	graph.queue_free()
	quit()
