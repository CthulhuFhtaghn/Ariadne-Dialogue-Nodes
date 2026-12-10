@tool
extends RefCounted
## Pulls the latest version of this addon from its git remote when the editor starts.
## Runs git in a background thread so the editor never waits on the network.
## Turn it off in Project Settings > Ariadne Dialogue Nodes > Auto Update.

const ADDON_DIR := "res://addons/ariadne_dialogue_nodes"
const REMOTE := "origin"
const BRANCH := "master"

var _thread: Thread
var _saved_locale := {}


func start() -> void:
	if _thread != null:
		return
	# Git translates its messages to the system language, and on Windows they
	# arrive in the console code page (e.g. Windows-1251) and print garbled.
	# English messages are plain ASCII.
	for key in ['LC_ALL', 'LANGUAGE']:
		_saved_locale[key] = OS.get_environment(key) if OS.has_environment(key) else null
		OS.set_environment(key, 'C' if key == 'LC_ALL' else 'en')
	_thread = Thread.new()
	_thread.start(_update.bind(ProjectSettings.globalize_path(ADDON_DIR)))


func stop() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	_thread = null
	_restore_locale()


func _restore_locale() -> void:
	for key in _saved_locale:
		if _saved_locale[key] == null:
			OS.unset_environment(key)
		else:
			OS.set_environment(key, _saved_locale[key])
	_saved_locale.clear()


func _update(path: String) -> void:
	var result := _run_update(path)
	_report.call_deferred(result)


func _run_update(path: String) -> Dictionary:
	if _git(path, ["rev-parse", "--git-dir"]).code != 0:
		return {}
	if _git(path, ["remote", "get-url", REMOTE]).code != 0:
		return {}
	var fetch: Dictionary = _git(path, ["fetch", "--quiet", REMOTE, BRANCH])
	if fetch.code != 0:
		return {"error": "Could not reach the addon repository: " + fetch.output}
	var upstream := REMOTE + "/" + BRANCH
	var behind: int = int(_git(path, ["rev-list", "--count", "HEAD.." + upstream]).output)
	var ahead: int = int(_git(path, ["rev-list", "--count", upstream + "..HEAD"]).output)
	var dirty := _has_local_edits(path)
	var result: Dictionary = {"ahead": ahead, "dirty": dirty, "updated": false}
	if behind == 0:
		return result
	if ahead > 0:
		result["error"] = "Local addon commits and remote updates have diverged; merge them manually."
		return result
	# A fresh submodule checkout is a detached HEAD, so move onto the branch first.
	if _git(path, ["symbolic-ref", "--quiet", "HEAD"]).code != 0:
		var has_branch: bool = _git(path, ["rev-parse", "--verify", "--quiet", BRANCH]).code == 0
		if has_branch and _git(path, ["merge-base", "--is-ancestor", BRANCH, upstream]).code != 0:
			result["error"] = "Local " + BRANCH + " branch has commits that are not on GitHub; merge them manually."
			return result
		var checkout: Dictionary = _git(path, ["checkout", "--quiet", "-B", BRANCH, upstream])
		if checkout.code != 0:
			result["error"] = "Could not switch the addon to " + BRANCH + ": " + checkout.output
			return result
	else:
		# --autostash keeps local edits (often just Godot re-importing assets)
		# from blocking the fast-forward.
		var merge: Dictionary = _git(path, ["merge", "--ff-only", "--autostash", "--quiet", upstream])
		if merge.code != 0:
			result["error"] = "Could not update the addon: " + merge.output
			return result
	result["updated"] = true
	result["log"] = _git(path, ["log", "--oneline", "-%d" % behind]).output
	return result


# Changes Godot makes on its own (re-imported .import files) are not the
# user's edits, so they do not count as unpushed local changes.
func _has_local_edits(path: String) -> bool:
	for line in _git(path, ["status", "--porcelain", "--untracked-files=no"]).output.split("\n", false):
		if not line.strip_edges().ends_with(".import"):
			return true
	return false


func _git(path: String, args: Array) -> Dictionary:
	var output := []
	var base := PackedStringArray(["-C", path, "-c", "core.quotepath=false", "-c", "i18n.logOutputEncoding=UTF-8"])
	var code := OS.execute("git", base + PackedStringArray(args), output, true)
	return {"code": code, "output": "".join(output).strip_edges()}


func _report(result: Dictionary) -> void:
	_restore_locale()
	if result.is_empty():
		return
	if result.has("error"):
		push_warning("Ariadne Dialogue auto-update: " + result["error"])
	if result.get("updated", false):
		print_rich("[color=green]Ariadne Dialogue Nodes updated:[/color]\n" + result["log"])
		push_warning("Ariadne Dialogue Nodes was updated. Restart the editor to load the new version.")
		EditorInterface.get_resource_filesystem().scan()
	if result.get("dirty", false) or result.get("ahead", 0) > 0:
		print_rich("[color=yellow]Ariadne Dialogue Nodes has local changes that are not pushed yet. Commit and push them so your other projects get them.[/color]")
