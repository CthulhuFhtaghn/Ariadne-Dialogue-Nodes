extends SceneTree
## Fails when an addon text file is not valid UTF-8 (for example after an
## editor saved it as Windows-1251) or starts with a byte order mark.

const ROOT := 'res://addons/ariadne_dialogue_nodes'
const TEXT_EXTENSIONS := ['gd', 'tscn', 'tres', 'cfg', 'import', 'uid', 'md', 'svg', 'txt']


func _initialize() -> void:
	var bad := PackedStringArray()
	_scan(ROOT, bad)
	if not bad.is_empty():
		printerr('Files that are not clean UTF-8:\n' + '\n'.join(bad))
		quit(1)
		return
	print('ARIADNE ENCODING TEST PASSED')
	quit()


func _scan(dir_path: String, bad: PackedStringArray) -> void:
	for sub in DirAccess.get_directories_at(dir_path):
		if not sub.begins_with('.'):
			_scan(dir_path.path_join(sub), bad)
	for file in DirAccess.get_files_at(dir_path):
		if not file.get_extension() in TEXT_EXTENSIONS:
			continue
		var path := dir_path.path_join(file)
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF:
			bad.append(path + ' (UTF-8 BOM)')
		elif not _is_utf8(bytes):
			bad.append(path)


func _is_utf8(bytes: PackedByteArray) -> bool:
	var i := 0
	var n := bytes.size()
	while i < n:
		var b := bytes[i]
		var extra := 0
		if b < 0x80:
			i += 1
			continue
		elif b >= 0xC2 and b <= 0xDF:
			extra = 1
		elif b >= 0xE0 and b <= 0xEF:
			extra = 2
		elif b >= 0xF0 and b <= 0xF4:
			extra = 3
		else:
			return false
		if i + extra >= n:
			return false
		for k in range(1, extra + 1):
			if bytes[i + k] & 0xC0 != 0x80:
				return false
		i += extra + 1
	return true
