extends RefCounted
## Test processor for a custom node type: marks the parser and continues.

static func process(parser: AriadneDialogueParser, fields: Dictionary) -> void:
	parser.set_meta('custom_ran', true)
	parser._proceed(fields.get('link', 'END'))
