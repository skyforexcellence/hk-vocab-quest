class_name VocabTheme
extends RefCounted

const FONT_REGULAR := preload("res://assets/template/fonts/ui_regular.tres")
const FONT_MEDIUM := preload("res://assets/template/fonts/ui_medium.tres")
const FONT_BOLD := preload("res://assets/template/fonts/ui_bold.tres")

const COL_BG_SCRIM := Color(0.035, 0.063, 0.114, 0.62)
const COL_PANEL := Color(0.067, 0.106, 0.173, 0.94)
const COL_PANEL_ALT := Color(0.098, 0.149, 0.235, 0.92)
const COL_PANEL_BORDER := Color(0.32, 0.49, 0.74, 0.42)
const COL_TEXT_PRIMARY := Color(0.953, 0.969, 0.992, 1.0)
const COL_TEXT_SECONDARY := Color(0.722, 0.792, 0.890, 1.0)
const COL_TEXT_MUTED := Color(0.553, 0.635, 0.753, 1.0)
const COL_GOLD := Color(0.961, 0.725, 0.259, 1.0)
const COL_GOLD_DARK := Color(0.075, 0.110, 0.180, 1.0)
const COL_EMERALD := Color(0.204, 0.827, 0.600, 1.0)
const COL_CORAL := Color(0.965, 0.388, 0.451, 1.0)
const COL_SKY := Color(0.220, 0.741, 0.973, 1.0)

static var _ui_scale: float = 1.0


static func set_ui_scale(scale: float, root: Control = null) -> void:
	_ui_scale = clampf(scale, 1.0, 1.35)
	if root != null:
		_apply_ui_scale_recursive(root)


static func scaled_font_size(size: int) -> int:
	return maxi(10, int(round(float(size) * _ui_scale)))


static func apply_font_size(control: Control, size: int) -> void:
	control.set_meta("vq_base_font_size", size)
	control.add_theme_font_size_override("font_size", scaled_font_size(size))


static func _apply_ui_scale_recursive(node: Node) -> void:
	if node is Control and node.has_meta("vq_base_font_size"):
		apply_font_size(node as Control, int(node.get_meta("vq_base_font_size")))
	for child: Node in node.get_children():
		_apply_ui_scale_recursive(child)


static func make_panel_style(
	bg: Color = COL_PANEL,
	border: Color = COL_PANEL_BORDER,
	radius: int = 16,
	border_width: int = 1,
	pad_x: int = 18,
	pad_y: int = 14
) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.content_margin_left = pad_x
	box.content_margin_right = pad_x
	box.content_margin_top = pad_y
	box.content_margin_bottom = pad_y
	box.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	box.shadow_size = 6
	box.shadow_offset = Vector2(0, 3)
	return box


static func style_button(
	button: Button,
	variant: String = "secondary",
	accent: Color = COL_GOLD,
	font_size: int = 16,
	radius: int = 12
) -> void:
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", FONT_BOLD if variant == "primary" else FONT_MEDIUM)
	apply_font_size(button, font_size)

	var normal_bg := Color(0.114, 0.173, 0.271, 0.94)
	var hover_bg := Color(0.153, 0.227, 0.349, 0.98)
	var pressed_bg := Color(0.090, 0.137, 0.220, 0.98)
	var border := Color(0.35, 0.52, 0.76, 0.45)
	var text_col := COL_TEXT_PRIMARY

	if variant == "primary":
		normal_bg = Color(0.910, 0.659, 0.200, 1.0)
		hover_bg = Color(0.976, 0.753, 0.298, 1.0)
		pressed_bg = Color(0.788, 0.545, 0.141, 1.0)
		border = Color(1.0, 0.86, 0.52, 0.85)
		text_col = COL_GOLD_DARK
	elif variant == "selected":
		normal_bg = Color(accent.r * 0.28 + 0.06, accent.g * 0.28 + 0.08, accent.b * 0.28 + 0.12, 0.98)
		hover_bg = Color(accent.r * 0.34 + 0.08, accent.g * 0.34 + 0.10, accent.b * 0.34 + 0.14, 1.0)
		pressed_bg = normal_bg
		border = accent
		text_col = COL_TEXT_PRIMARY
	elif variant == "correct":
		normal_bg = Color(0.075, 0.310, 0.227, 0.96)
		hover_bg = normal_bg
		pressed_bg = normal_bg
		border = COL_EMERALD
		text_col = Color(0.92, 1.0, 0.96, 1.0)
	elif variant == "wrong":
		normal_bg = Color(0.345, 0.102, 0.145, 0.96)
		hover_bg = normal_bg
		pressed_bg = normal_bg
		border = COL_CORAL
		text_col = Color(1.0, 0.93, 0.94, 1.0)
	elif variant == "ghost":
		normal_bg = Color(0.082, 0.125, 0.200, 0.72)
		hover_bg = Color(0.130, 0.192, 0.302, 0.90)
		pressed_bg = Color(0.070, 0.106, 0.173, 0.90)
		border = Color(0.32, 0.48, 0.72, 0.30)
		text_col = COL_TEXT_SECONDARY
	elif variant == "tile":
		normal_bg = Color(0.137, 0.212, 0.329, 0.96)
		hover_bg = Color(0.196, 0.294, 0.443, 1.0)
		pressed_bg = Color(0.102, 0.157, 0.251, 0.98)
		border = Color(0.45, 0.64, 0.88, 0.55)
		text_col = COL_TEXT_PRIMARY

	var normal := make_panel_style(normal_bg, border, radius, 2 if variant in ["selected", "correct", "wrong", "primary"] else 1, 14, 10)
	var hover := make_panel_style(hover_bg, border.lightened(0.18), radius, 2 if variant in ["selected", "primary"] else 1, 14, 10)
	var pressed := make_panel_style(pressed_bg, border, radius, 2, 14, 10)
	var disabled := make_panel_style(Color(0.08, 0.11, 0.16, 0.45), Color(0.25, 0.32, 0.44, 0.25), radius, 1, 14, 10)
	var disabled_text := Color(0.55, 0.62, 0.72, 0.55)
	if variant in ["correct", "wrong"]:
		disabled = normal
		disabled_text = text_col

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_color_override("font_color", text_col)
	button.add_theme_color_override("font_hover_color", text_col)
	button.add_theme_color_override("font_pressed_color", text_col)
	button.add_theme_color_override("font_focus_color", text_col)
	button.add_theme_color_override("font_disabled_color", disabled_text)


static func style_line_edit(edit: LineEdit, font_size: int = 16) -> void:
	edit.add_theme_font_override("font", FONT_REGULAR)
	apply_font_size(edit, font_size)
	var normal := make_panel_style(Color(0.055, 0.086, 0.145, 0.96), Color(0.36, 0.54, 0.80, 0.55), 12, 1, 14, 10)
	var focus := make_panel_style(Color(0.067, 0.106, 0.176, 0.98), COL_GOLD, 12, 2, 14, 10)
	edit.add_theme_stylebox_override("normal", normal)
	edit.add_theme_stylebox_override("focus", focus)
	edit.add_theme_color_override("font_color", COL_TEXT_PRIMARY)
	edit.add_theme_color_override("font_placeholder_color", COL_TEXT_MUTED)
	edit.add_theme_color_override("caret_color", COL_GOLD)


static func style_progress_bar(bar: ProgressBar, fill_color: Color = COL_EMERALD, radius: int = 6) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.11, 0.17, 0.27, 0.90)
	bg.set_corner_radius_all(radius)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(radius)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	bar.show_percentage = false


static func make_label(
	text: String,
	size: int = 16,
	color: Color = COL_TEXT_PRIMARY,
	bold: bool = false,
	wrap: bool = false,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", FONT_BOLD if bold else FONT_REGULAR)
	apply_font_size(lbl, size)
	lbl.add_theme_color_override("font_color", color)
	lbl.horizontal_alignment = align
	if wrap:
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl
