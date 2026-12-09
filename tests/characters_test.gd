extends SceneTree

func _initialize() -> void:
	call_deferred("test")

func test() -> void:
	var first := AriadneCharacter.new()
	first.name = "Alice"
	var second := AriadneCharacter.new()
	second.name = "Bea"
	assert(ResourceSaver.save(first, "user://ariadne_first.tres") == OK)
	assert(ResourceSaver.save(second, "user://ariadne_second.tres") == OK)
	first = load("user://ariadne_first.tres")
	second = load("user://ariadne_second.tres")
	var characters: Array[AriadneCharacter] = [first, second]
	var graph = load("res://addons/ariadne_dialogue_nodes/editor/Graph.tscn").instantiate()
	root.add_child(graph)
	graph._on_characters_updated(characters)
	var node = graph.add_node(1)
	node._on_speaker_selected(2)
	assert(node.cur_speaker == second)
	assert(node.speaker.get_popup().is_item_radio_checkable(2))
	assert(node.speaker.get_popup().is_item_checked(2))
	assert(node.custom_speaker.text == "Bea")
	assert(node.speaker.get_parent() == node.custom_speaker)
	var reversed: Array[AriadneCharacter] = [second, first]
	graph._on_characters_updated(reversed)
	assert(node.cur_speaker == second)
	assert(not node.custom_speaker.editable)
	var data: AriadneDialogueData = graph.get_data()
	data.characters = reversed
	assert(ResourceSaver.save(data, "user://ariadne_characters_dialogue.tres") == OK)
	var loaded = ResourceLoader.load("user://ariadne_characters_dialogue.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	assert(loaded.nodes["1_1"].speaker.resource_path == second.resource_path)
	var parser := AriadneDialogueParser.new()
	parser.set_data(loaded)
	var displayed: Array = []
	parser.dialogue_processed.connect(func(speaker, _text, _options): displayed.append(speaker))
	parser._process_dialogue(loaded.nodes["1_1"])
	assert(displayed.size() == 1 and displayed[0].resource_path == second.resource_path)
	parser.free()
	var embedded := AriadneCharacter.new()
	embedded.name = "Embedded"
	var with_empty: Array[AriadneCharacter] = [first, null, embedded]
	data.characters = with_empty
	assert(ResourceSaver.save(data, "user://ariadne_characters_embedded.tres") == OK)
	var embedded_data = ResourceLoader.load("user://ariadne_characters_embedded.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	assert(embedded_data.characters.size() == 3)
	assert(embedded_data.characters[1] == null)
	assert(embedded_data.characters[2].name == "Embedded")
	var reduced: Array[AriadneCharacter] = [first]
	graph._on_characters_updated(reduced)
	assert(node.cur_speaker == second)
	assert(node.custom_speaker.text == "Bea")
	second.name = "Renamed"
	graph._on_characters_updated(reduced)
	assert(node.custom_speaker.text == "Renamed")
	node._on_speaker_selected(0)
	assert(node.custom_speaker.editable)
	assert(node.custom_speaker.text == "")
	assert(node.speaker.get_popup().is_item_checked(0))
	node.custom_speaker.text = "Guest"
	node._on_custom_speaker_changed("Guest")
	assert(node._to_dict(graph).speaker == "Guest")
	node._on_custom_speaker_timer_timeout()
	assert(node.cur_speaker == null and node.custom_speaker.text == "Guest")
	print("ARIADNE CHARACTER RESOURCES TEST PASSED")
	graph.queue_free()
	quit()
