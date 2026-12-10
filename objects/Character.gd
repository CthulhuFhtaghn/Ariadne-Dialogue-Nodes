@tool
@icon('res://addons/ariadne_dialogue_nodes/icons/Character.svg')
## The data for a speaker in a dialogue.
class_name AriadneCharacter
extends Resource

## Placeholder for the character's name in [member name_format] and [member line_format].
const NAME_PLACEHOLDER := '{name}'
## Placeholder for the line text in [member line_format].
const TEXT_PLACEHOLDER := '{text}'

@export var name: String = '':
	set(value):
		name = value
		emit_changed()
@export var image: Texture2D:
	set(value):
		image = value
		emit_changed()
@export var color: Color = Color.WHITE:
	set(value):
		color = value
		emit_changed()
@export_group('Text style')
## BBCode template for the displayed name. [code]{name}[/code] is replaced by
## [member name]; without it the template is put in front of the name.[br]
## Example: [code][b][color=#ff8080]{name}[/color][/b][/code]. Empty shows the plain name.
@export_multiline var name_format: String = '':
	set(value):
		name_format = value
		emit_changed()
## BBCode template applied to every line this character speaks.
## [code]{text}[/code] is replaced by the line and [code]{name}[/code] by
## [member name]; without [code]{text}[/code] the template is put in front of the line.[br]
## Example: [code][i][color=#c0c0ff]{text}[/color][/i][/code]. Empty shows the line as written.
@export_multiline var line_format: String = '':
	set(value):
		line_format = value
		emit_changed()


## Returns [member name] with [member name_format] applied, as BBCode.
func get_display_name() -> String:
	if name_format.is_empty():
		return name
	if not name_format.contains(NAME_PLACEHOLDER):
		return name_format + name
	return name_format.replace(NAME_PLACEHOLDER, name)


## Returns [param text] with [member line_format] applied, as BBCode.
func format_line(text: String) -> String:
	if line_format.is_empty():
		return text
	# Replace {name} first so placeholders inside the line itself stay untouched.
	var template := line_format.replace(NAME_PLACEHOLDER, name)
	if not template.contains(TEXT_PLACEHOLDER):
		return template + text
	return template.replace(TEXT_PLACEHOLDER, text)
