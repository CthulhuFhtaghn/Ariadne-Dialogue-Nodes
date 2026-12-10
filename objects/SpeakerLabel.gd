@tool
## Speaker name label: a [RichTextLabel] (so names can use BBCode) that keeps
## the look the current theme gives to a [Label].
extends RichTextLabel

var _applying_theme := false


func _init() -> void:
	bbcode_enabled = true
	fit_content = true
	autowrap_mode = TextServer.AUTOWRAP_OFF
	scroll_active = false
	selection_enabled = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and not _applying_theme:
		_applying_theme = true
		add_theme_stylebox_override('normal', get_theme_stylebox('normal', 'Label'))
		add_theme_font_override('normal_font', get_theme_font('font', 'Label'))
		add_theme_font_size_override('normal_font_size', get_theme_font_size('font_size', 'Label'))
		add_theme_color_override('default_color', get_theme_color('font_color', 'Label'))
		add_theme_color_override('font_shadow_color', get_theme_color('font_shadow_color', 'Label'))
		add_theme_color_override('font_outline_color', get_theme_color('font_outline_color', 'Label'))
		for constant in ['shadow_offset_x', 'shadow_offset_y', 'shadow_outline_size', 'outline_size', 'line_separation']:
			add_theme_constant_override(constant, get_theme_constant(constant, 'Label'))
		_applying_theme = false
