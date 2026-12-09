@tool
extends RefCounted
## Pulls the latest version of this addon from its git remote when the editor starts.
## Runs git in a background thread so the editor never waits on the network.

const ADDON_DIR := "res://addons/ariadne_dialogue_nodes"
const REMOTE := "origin"
const BRANCH := "master"

var _thread: Thread


func start() -> void:
	if _thread != null:
		return
	_thread = Thread.new()
	_thread.start(_update.bind(ProjectSettings.globalize_path(ADDON_DIR)))


func stop() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	_thread = null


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
	var dirty: bool = not _git(path, ["status", "--porcelain"]).output.is_empty()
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
		var merge: Dictionary = _git(path, ["merge", "--ff-only", "--quiet", upstream])
		if merge.code != 0:
			result["error"] = "Could not update the addon: " + merge.output
			return result
	result["updated"] = true
	result["log"] = _git(path, ["log", "--oneline", "-%d" % behind]).output
	return result


func _git(path: String, args: Array) -> Dictionary:
	var output := []
	var code := OS.execute("git", PackedStringArray(["-C", path]) + PackedStringArray(args), output, true)
	return {"code": code, "output": "".join(output).strip_edges()}


func _report(result: Dictionary) -> void:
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
