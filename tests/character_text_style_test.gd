extends SceneTree

func _initialize() -> void:
	call_deferred("test")

func test() -> void:
	var alice := AriadneCharacter.new()
	alice.name = "Alice"
	# Empty formats leave everything unchanged.
	assert(alice.get_display_name() == "Alice")
	assert(alice.format_line("Hi {{X}}") == "Hi {{X}}")
	alice.name_format = "[b][color=#ff8080]{name}[/color][/b]"
	alice.line_format = "[i]{name}: {text}[/i]"
	assert(alice.get_display_name() == "[b][color=#ff8080]Alice[/color][/b]")
	# {name} inside the line itself is not replaced.
	assert(alice.format_line("say {name}") == "[i]Alice: say {name}[/i]")
	# Without a placeholder the template is a prefix.
	alice.name_format = "[u]"
	alice.line_format = "[shake]"
	assert(alice.get_display_name() == "[u]Alice")
	assert(alice.format_line("boo") == "[shake]boo")
	alice.name_format = "[b]{name}[/b]"
	alice.line_format = "[i]{text}[/i]"
	assert(ResourceSaver.save(alice, "user://ariadne_styled.tres") == OK)
	alice = ResourceLoader.load("user://ariadne_styled.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	assert(alice.line_format == "[i]{text}[/i]" and alice.name_format == "[b]{name}[/b]")

	var data := AriadneDialogueData.new()
	data.characters = [alice] as Array[AriadneCharacter]
	data.variables = {"COINS": {"type": TYPE_INT, "value": 3}}
	data.starts = {"S": "0_1"}
	data.nodes = {
		"0_1": {"link": "1_1"},
		"1_1": {"speaker": alice, "dialogue": "I have {{COINS}}", "link": "1_2"},
		"1_2": {"speaker": "Narrator", "dialogue": "Plain", "link": "10_1"},
		"10_1": {"options": {0: {"text": "Ok", "link": "END"}}},
	}
	for display_script in [load("res://addons/ariadne_dialogue_nodes/objects/DialogueBox.gd"), load("res://addons/ariadne_dialogue_nodes/objects/DialogueBubble.gd")]:
		var display = display_script.new()
		root.add_child(display)
		var label: RichTextLabel = display.speaker_label
		# The name label keeps the theme's Label look, not the RichTextLabel panel.
		assert(label.get_theme_stylebox("normal") == label.get_theme_stylebox("normal", "Label"))
		assert(label.get_theme_color("default_color") == label.get_theme_color("font_color", "Label"))
		var seen: Array = []
		display.dialogue_processed.connect(func(speaker, text, _options): seen.append([speaker, text]))
		display.data = data
		display.start("S")
		assert(seen.size() == 1)
		assert(seen[0][1] == "[i]I have 3[/i]")
		assert(label.text == "[b]Alice[/b]")
		assert(label.get_parsed_text() == "Alice")
		await process_frame
		assert(label.get_minimum_size().x > 0.0)
		display._dialogue_parser.select_option(0)
		assert(seen.size() == 2)
		# Plain string speakers and their lines are untouched.
		assert(seen[1][1] == "Plain" and label.text == "Narrator")
		display.queue_free()
	print("ARIADNE CHARACTER TEXT STYLE TEST PASSED")
	quit()
