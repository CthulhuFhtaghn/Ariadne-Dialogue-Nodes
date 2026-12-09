extends SceneTree

func _initialize() -> void:
	for file in ["bubbly", "bubblyClean", "bubblyCleanLight", "pixelart", "tech"]:
		var path: String = "res://addons/ariadne_dialogue_nodes/themes/" + file + ".theme"
		for dependency in ResourceLoader.get_dependencies(path):
			assert(not dependency.contains("res://addons/dialogue_nodes/"))
		assert(ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) is Theme)
	print("ARIADNE THEME DEPENDENCIES PASSED")
	quit()

