extends Control

const OpenSourceLicenses = preload("res://scripts/manus/open_source_licenses.gd")

const TEX_BACKDROP := preload("res://assets/art/backdrop.png")
const TEX_TROPHY := preload("res://assets/art/badge_trophy.png")
const TEX_BOOK := preload("res://assets/art/badge_book.png")
const TIER_TEXTURES := {
	1: preload("res://assets/art/tier_1.png"),
	2: preload("res://assets/art/tier_2.png"),
	3: preload("res://assets/art/tier_3.png"),
	4: preload("res://assets/art/tier_4.png"),
	5: preload("res://assets/art/tier_5.png"),
}

const MODES := ["mixed", "meaning", "cloze", "spelling"]
const DICT_PAGE_SIZE := 45

var _vocab: VocabStore
var _session: QuizSession
var _screen := "home"
var _selected_level := 1
var _selected_mode := "mixed"
var _paused := false

# Spelling input state
var _spelling_chars: Array[String] = []
var _spelling_used_tiles: Array[int] = []
var _letter_tile_buttons: Array[Button] = []

# Dictionary pagination state
var _dict_filter := "all"
var _dict_query := ""
var _dict_limit := DICT_PAGE_SIZE
var _dict_filter_buttons: Dictionary = {}

# Layout & safe-area nodes
var _backdrop: TextureRect
var _scrim: ColorRect
var _safe_margin: MarginContainer
var _shell_center: CenterContainer
var _shell_box: Control
var _panel_surfaces: Array[PanelContainer] = []

# Screen containers
var _home_screen: Control
var _quiz_screen: Control
var _result_screen: Control
var _review_screen: Control
var _dict_screen: Control
var _pause_overlay: Control

# Home references
var _home_mastery_label: Label
var _home_mastery_bar: ProgressBar
var _home_stats_label: Label
var _level_grid: GridContainer
var _level_cards: Dictionary = {}
var _mode_grid: GridContainer
var _mode_buttons: Dictionary = {}
var _home_sub_actions: GridContainer
var _home_start_btn: Button
var _home_review_btn: Button
var _home_dict_btn: Button

# Quiz references
var _quiz_level_label: Label
var _quiz_progress_label: Label
var _quiz_score_label: Label
var _quiz_hud_grid: GridContainer
var _quiz_progress_bar: ProgressBar
var _quiz_mode_badge: Label
var _quiz_prompt_title: Label
var _quiz_main_text: Label
var _quiz_sub_text: Label
var _quiz_options_box: VBoxContainer
var _quiz_option_buttons: Array[Button] = []
var _quiz_spelling_box: VBoxContainer
var _quiz_spelling_slots: Label
var _quiz_spelling_sub: Label
var _quiz_spelling_tiles_grid: GridContainer
var _quiz_hint_btn: Button
var _quiz_submit_btn: Button
var _quiz_speak_button: MenuButton
var _quiz_feedback_panel: PanelContainer
var _quiz_feedback_title: Label
var _quiz_feedback_answer: Label
var _quiz_feedback_example: Label
var _quiz_next_btn: Button

# Result references
var _result_title_label: Label
var _result_score_value: Label
var _result_accuracy_value: Label
var _result_combo_value: Label
var _result_time_value: Label
var _result_summary_label: Label
var _result_breakdown_list: VBoxContainer
var _result_stat_grid: GridContainer
var _result_actions_grid: GridContainer
var _result_retry_wrong_btn: Button
var _result_play_again_btn: Button

# Review references
var _review_count_label: Label
var _review_actions_row: HBoxContainer
var _review_list: VBoxContainer

# Dictionary references
var _dict_search_input: LineEdit
var _dict_count_label: Label
var _dict_list: VBoxContainer
var _dict_more_btn: Button


func _ready() -> void:
	_vocab = VocabStore.new()
	_session = QuizSession.new()
	_selected_level = SaveStore.get_selected_level()
	_selected_mode = SaveStore.get_selected_mode()
	VocabTheme.set_ui_scale(_font_scale_for_width(get_viewport_rect().size.x))

	_build_shell()
	_build_home_screen()
	_build_quiz_screen()
	_build_result_screen()
	_build_review_screen()
	_build_dict_screen()
	_build_pause_overlay()

	TuningStore.value_changed.connect(_on_tuning_changed)
	SaveStore.progress_changed.connect(_on_progress_changed)
	get_viewport().size_changed.connect(_apply_responsive_layout)

	_apply_opacity_tuning()
	_show_home()
	call_deferred("_apply_responsive_layout")


func _process(delta: float) -> void:
	if _screen == "quiz" and not _paused and not _session.finished and not _session.answered_current:
		_session.elapsed_seconds += delta


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if _screen == "quiz":
			_toggle_pause()
			get_viewport().set_input_as_handled()
			return
		elif _screen in ["review", "dictionary", "result"]:
			_show_home()
			get_viewport().set_input_as_handled()
			return

	if _screen != "quiz" or _paused:
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var key_ev := event as InputEventKey
		if _session.answered_current:
			if key_ev.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_on_next_question()
				get_viewport().set_input_as_handled()
			return

		var q := _session.current_question()
		if q.is_empty():
			return
		var q_type := str(q.type)
		if q_type in ["meaning", "cloze"]:
			var idx := -1
			match key_ev.keycode:
				KEY_1: idx = 0
				KEY_2: idx = 1
				KEY_3: idx = 2
				KEY_4: idx = 3
			if idx >= 0 and idx < _quiz_option_buttons.size() and _quiz_option_buttons[idx].visible:
				_on_option_chosen(idx)
				get_viewport().set_input_as_handled()
		elif q_type == "spelling":
			if key_ev.keycode == KEY_BACKSPACE:
				_on_spelling_backspace()
				get_viewport().set_input_as_handled()
			elif key_ev.keycode in [KEY_ENTER, KEY_KP_ENTER]:
				_on_spelling_submit()
				get_viewport().set_input_as_handled()
			elif key_ev.unicode >= 65 and key_ev.unicode <= 90:
				_append_typed_char(char(key_ev.unicode + 32))
				get_viewport().set_input_as_handled()
			elif key_ev.unicode >= 97 and key_ev.unicode <= 122:
				_append_typed_char(char(key_ev.unicode))
				get_viewport().set_input_as_handled()


func _build_shell() -> void:
	_backdrop = TextureRect.new()
	_backdrop.texture = TEX_BACKDROP
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop)

	_scrim = ColorRect.new()
	_scrim.color = VocabTheme.COL_BG_SCRIM
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scrim)

	_safe_margin = MarginContainer.new()
	_safe_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_margin)

	_shell_center = CenterContainer.new()
	_shell_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shell_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_safe_margin.add_child(_shell_center)

	_shell_box = Control.new()
	_shell_box.custom_minimum_size = Vector2(900, 640)
	_shell_center.add_child(_shell_box)


func _register_surface(panel: PanelContainer) -> PanelContainer:
	_panel_surfaces.append(panel)
	return panel


func _make_scroll_page() -> Array:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.visible = false
	_shell_box.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 12)
	scroll.add_child(vbox)
	return [scroll, vbox]


# ==============================================================================
# HOME SCREEN
# ==============================================================================
func _build_home_screen() -> void:
	var pair := _make_scroll_page()
	_home_screen = pair[0]
	var root_box: VBoxContainer = pair[1]

	var hero := _register_surface(PanelContainer.new())
	hero.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, Color(0.96, 0.73, 0.26, 0.45), 18, 1, 20, 14))
	root_box.add_child(hero)

	var hero_v := VBoxContainer.new()
	hero_v.add_theme_constant_override("separation", 8)
	hero.add_child(hero_v)

	var hero_top := HBoxContainer.new()
	hero_top.add_theme_constant_override("separation", 14)
	hero_v.add_child(hero_top)

	var book_icon := TextureRect.new()
	book_icon.texture = TEX_BOOK
	book_icon.custom_minimum_size = Vector2(56, 56)
	book_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	book_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hero_top.add_child(book_icon)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	hero_top.add_child(title_col)

	var title_lbl := VocabTheme.make_label(I18n.t("app.title"), 26, VocabTheme.COL_TEXT_PRIMARY, true, true)
	title_col.add_child(title_lbl)

	var sub_lbl := VocabTheme.make_label(I18n.t("app.subtitle"), 14, VocabTheme.COL_GOLD, false, true)
	title_col.add_child(sub_lbl)

	_home_mastery_label = VocabTheme.make_label("", 14, VocabTheme.COL_TEXT_SECONDARY, false, true)
	hero_v.add_child(_home_mastery_label)

	_home_mastery_bar = ProgressBar.new()
	_home_mastery_bar.custom_minimum_size = Vector2(0, 10)
	_home_mastery_bar.max_value = 2000.0
	VocabTheme.style_progress_bar(_home_mastery_bar, VocabTheme.COL_EMERALD, 5)
	hero_v.add_child(_home_mastery_bar)

	_home_stats_label = VocabTheme.make_label("", 13, VocabTheme.COL_TEXT_MUTED, false, true)
	hero_v.add_child(_home_stats_label)

	var level_panel := _register_surface(PanelContainer.new())
	level_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, VocabTheme.COL_PANEL_BORDER, 16, 1, 16, 12))
	root_box.add_child(level_panel)

	var lv_v := VBoxContainer.new()
	lv_v.add_theme_constant_override("separation", 10)
	level_panel.add_child(lv_v)

	lv_v.add_child(VocabTheme.make_label(I18n.t("home.select_level"), 15, VocabTheme.COL_TEXT_PRIMARY, true, true))

	_level_grid = GridContainer.new()
	_level_grid.columns = 5
	_level_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_level_grid.add_theme_constant_override("h_separation", 8)
	_level_grid.add_theme_constant_override("v_separation", 8)
	lv_v.add_child(_level_grid)

	for meta: Dictionary in _vocab.get_levels():
		var lv_id := int(meta.id)
		var card_btn := Button.new()
		card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_btn.custom_minimum_size = Vector2(0, 122)
		card_btn.clip_text = true
		card_btn.pressed.connect(_select_level.bind(lv_id))
		AudioDirector.register_button(card_btn)
		_level_grid.add_child(card_btn)

		var inner := MarginContainer.new()
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_theme_constant_override("margin_left", 8)
		inner.add_theme_constant_override("margin_right", 8)
		inner.add_theme_constant_override("margin_top", 8)
		inner.add_theme_constant_override("margin_bottom", 8)
		card_btn.add_child(inner)

		var cv := VBoxContainer.new()
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_theme_constant_override("separation", 3)
		inner.add_child(cv)

		var crest := TextureRect.new()
		crest.texture = TIER_TEXTURES[lv_id]
		crest.custom_minimum_size = Vector2(44, 44)
		crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(crest)

		var name_lbl := VocabTheme.make_label("Lv%d %s" % [lv_id, str(meta.name)], 14, VocabTheme.COL_TEXT_PRIMARY, true, false, HORIZONTAL_ALIGNMENT_CENTER)
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(name_lbl)

		var sub_txt := VocabTheme.make_label(str(meta.subtitle), 12, VocabTheme.COL_TEXT_SECONDARY, false, false, HORIZONTAL_ALIGNMENT_CENTER)
		sub_txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(sub_txt)

		var prog_lbl := VocabTheme.make_label("0 / 400", 12, meta.accent as Color, true, false, HORIZONTAL_ALIGNMENT_CENTER)
		prog_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(prog_lbl)

		_level_cards[lv_id] = {"button": card_btn, "progress": prog_lbl, "accent": meta.accent as Color}

	var mode_panel := _register_surface(PanelContainer.new())
	mode_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, VocabTheme.COL_PANEL_BORDER, 16, 1, 16, 12))
	root_box.add_child(mode_panel)

	var mode_v := VBoxContainer.new()
	mode_v.add_theme_constant_override("separation", 10)
	mode_panel.add_child(mode_v)

	mode_v.add_child(VocabTheme.make_label(I18n.t("home.select_mode"), 15, VocabTheme.COL_TEXT_PRIMARY, true, true))

	_mode_grid = GridContainer.new()
	_mode_grid.columns = 4
	_mode_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_grid.add_theme_constant_override("h_separation", 8)
	_mode_grid.add_theme_constant_override("v_separation", 8)
	mode_v.add_child(_mode_grid)

	for mode_id: String in MODES:
		var m_btn := Button.new()
		m_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m_btn.custom_minimum_size = Vector2(0, 56)
		m_btn.text = "%s\n%s" % [I18n.t("mode." + mode_id), I18n.t("mode." + mode_id + ".desc")]
		m_btn.pressed.connect(_select_mode.bind(mode_id))
		AudioDirector.register_button(m_btn)
		_mode_grid.add_child(m_btn)
		_mode_buttons[mode_id] = m_btn

	var actions_box := VBoxContainer.new()
	actions_box.add_theme_constant_override("separation", 8)
	root_box.add_child(actions_box)

	_home_start_btn = Button.new()
	_home_start_btn.custom_minimum_size = Vector2(0, 54)
	_home_start_btn.text = I18n.t("home.start")
	VocabTheme.style_button(_home_start_btn, "primary", VocabTheme.COL_GOLD, 18, 14)
	_home_start_btn.pressed.connect(_start_selected_round)
	AudioDirector.register_button(_home_start_btn)
	actions_box.add_child(_home_start_btn)

	_home_sub_actions = GridContainer.new()
	_home_sub_actions.columns = 2
	_home_sub_actions.add_theme_constant_override("h_separation", 10)
	_home_sub_actions.add_theme_constant_override("v_separation", 8)
	actions_box.add_child(_home_sub_actions)

	_home_review_btn = Button.new()
	_home_review_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_home_review_btn.custom_minimum_size = Vector2(0, 46)
	VocabTheme.style_button(_home_review_btn, "secondary", VocabTheme.COL_CORAL, 15, 12)
	_home_review_btn.pressed.connect(_show_review)
	AudioDirector.register_button(_home_review_btn)
	_home_sub_actions.add_child(_home_review_btn)

	_home_dict_btn = Button.new()
	_home_dict_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_home_dict_btn.custom_minimum_size = Vector2(0, 46)
	_home_dict_btn.text = I18n.t("home.dictionary")
	VocabTheme.style_button(_home_dict_btn, "secondary", VocabTheme.COL_SKY, 15, 12)
	_home_dict_btn.pressed.connect(_show_dictionary)
	AudioDirector.register_button(_home_dict_btn)
	_home_sub_actions.add_child(_home_dict_btn)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	root_box.add_child(footer)

	var note_lbl := VocabTheme.make_label(I18n.t("app.badge_note"), 12, VocabTheme.COL_TEXT_MUTED, false, true)
	note_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(note_lbl)

	var lic_btn := Button.new()
	lic_btn.name = "OpenSourceLicensesButton"
	lic_btn.text = I18n.t("home.licenses")
	lic_btn.custom_minimum_size = Vector2(92, 32)
	VocabTheme.style_button(lic_btn, "ghost", VocabTheme.COL_TEXT_SECONDARY, 12, 8)
	lic_btn.pressed.connect(func() -> void: OpenSourceLicenses.open(self))
	AudioDirector.register_button(lic_btn)
	footer.add_child(lic_btn)


# ==============================================================================
# QUIZ SCREEN
# ==============================================================================
func _build_quiz_screen() -> void:
	var pair := _make_scroll_page()
	_quiz_screen = pair[0]
	var root_box: VBoxContainer = pair[1]

	var hud_panel := _register_surface(PanelContainer.new())
	hud_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, VocabTheme.COL_PANEL_BORDER, 14, 1, 14, 10))
	root_box.add_child(hud_panel)

	var hud_v := VBoxContainer.new()
	hud_v.add_theme_constant_override("separation", 8)
	hud_panel.add_child(hud_v)

	_quiz_hud_grid = GridContainer.new()
	_quiz_hud_grid.columns = 4
	_quiz_hud_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quiz_hud_grid.add_theme_constant_override("h_separation", 10)
	_quiz_hud_grid.add_theme_constant_override("v_separation", 6)
	hud_v.add_child(_quiz_hud_grid)

	var pause_btn := Button.new()
	pause_btn.text = I18n.t("quiz.pause")
	pause_btn.custom_minimum_size = Vector2(76, 38)
	VocabTheme.style_button(pause_btn, "ghost", VocabTheme.COL_TEXT_PRIMARY, 14, 10)
	pause_btn.pressed.connect(_toggle_pause)
	AudioDirector.register_button(pause_btn, true)
	_quiz_hud_grid.add_child(pause_btn)

	_quiz_level_label = VocabTheme.make_label("", 14, VocabTheme.COL_GOLD, true, false)
	_quiz_level_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quiz_hud_grid.add_child(_quiz_level_label)

	_quiz_progress_label = VocabTheme.make_label("", 14, VocabTheme.COL_TEXT_SECONDARY, true, false, HORIZONTAL_ALIGNMENT_CENTER)
	_quiz_hud_grid.add_child(_quiz_progress_label)

	_quiz_score_label = VocabTheme.make_label("", 14, VocabTheme.COL_EMERALD, true, false, HORIZONTAL_ALIGNMENT_RIGHT)
	_quiz_hud_grid.add_child(_quiz_score_label)

	_quiz_progress_bar = ProgressBar.new()
	_quiz_progress_bar.custom_minimum_size = Vector2(0, 8)
	VocabTheme.style_progress_bar(_quiz_progress_bar, VocabTheme.COL_GOLD, 4)
	hud_v.add_child(_quiz_progress_bar)

	var q_panel := _register_surface(PanelContainer.new())
	q_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, Color(0.38, 0.56, 0.82, 0.45), 18, 1, 20, 14))
	root_box.add_child(q_panel)

	var q_v := VBoxContainer.new()
	q_v.add_theme_constant_override("separation", 8)
	q_panel.add_child(q_v)

	_quiz_mode_badge = VocabTheme.make_label("", 13, VocabTheme.COL_SKY, true, false)
	q_v.add_child(_quiz_mode_badge)

	_quiz_prompt_title = VocabTheme.make_label("", 14, VocabTheme.COL_TEXT_SECONDARY, false, true)
	q_v.add_child(_quiz_prompt_title)

	_quiz_main_text = VocabTheme.make_label("", 30, VocabTheme.COL_TEXT_PRIMARY, true, true, HORIZONTAL_ALIGNMENT_CENTER)
	_quiz_main_text.custom_minimum_size = Vector2(0, 44)
	q_v.add_child(_quiz_main_text)

	_quiz_sub_text = VocabTheme.make_label("", 16, VocabTheme.COL_GOLD, false, true, HORIZONTAL_ALIGNMENT_CENTER)
	q_v.add_child(_quiz_sub_text)

	_quiz_speak_button = MenuButton.new()
	_quiz_speak_button.text = I18n.t("quiz.speak")
	_quiz_speak_button.custom_minimum_size = Vector2(0, 46)
	_quiz_speak_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	VocabTheme.style_button(_quiz_speak_button, "secondary", VocabTheme.COL_SKY, 16, 12)
	_quiz_speak_button.get_popup().add_item(I18n.t("quiz.speak.word"), 0)
	_quiz_speak_button.get_popup().add_item(I18n.t("quiz.speak.example"), 1)
	_quiz_speak_button.get_popup().id_pressed.connect(_on_speak_menu_selected)
	AudioDirector.register_button(_quiz_speak_button)
	q_v.add_child(_quiz_speak_button)

	_quiz_options_box = VBoxContainer.new()
	_quiz_options_box.add_theme_constant_override("separation", 7)
	q_v.add_child(_quiz_options_box)

	for idx: int in 4:
		var opt_btn := Button.new()
		opt_btn.custom_minimum_size = Vector2(0, 46)
		opt_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		opt_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		VocabTheme.style_button(opt_btn, "secondary", VocabTheme.COL_SKY, 16, 12)
		opt_btn.pressed.connect(_on_option_chosen.bind(idx))
		AudioDirector.register_button(opt_btn)
		_quiz_options_box.add_child(opt_btn)
		_quiz_option_buttons.append(opt_btn)

	_quiz_spelling_box = VBoxContainer.new()
	_quiz_spelling_box.add_theme_constant_override("separation", 10)
	q_v.add_child(_quiz_spelling_box)

	var slot_panel := PanelContainer.new()
	slot_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(Color(0.047, 0.075, 0.129, 0.96), VocabTheme.COL_GOLD, 12, 2, 16, 12))
	_quiz_spelling_box.add_child(slot_panel)

	_quiz_spelling_slots = VocabTheme.make_label("", 28, VocabTheme.COL_TEXT_PRIMARY, true, true, HORIZONTAL_ALIGNMENT_CENTER)
	slot_panel.add_child(_quiz_spelling_slots)

	_quiz_spelling_sub = VocabTheme.make_label("", 13, VocabTheme.COL_TEXT_MUTED, false, true, HORIZONTAL_ALIGNMENT_CENTER)
	_quiz_spelling_box.add_child(_quiz_spelling_sub)

	_quiz_spelling_tiles_grid = GridContainer.new()
	_quiz_spelling_tiles_grid.columns = 7
	_quiz_spelling_tiles_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quiz_spelling_tiles_grid.add_theme_constant_override("h_separation", 6)
	_quiz_spelling_tiles_grid.add_theme_constant_override("v_separation", 6)
	_quiz_spelling_box.add_child(_quiz_spelling_tiles_grid)

	var spell_ctrl_row := HBoxContainer.new()
	spell_ctrl_row.add_theme_constant_override("separation", 8)
	_quiz_spelling_box.add_child(spell_ctrl_row)

	_quiz_hint_btn = Button.new()
	_quiz_hint_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quiz_hint_btn.custom_minimum_size = Vector2(0, 44)
	_quiz_hint_btn.text = I18n.t("quiz.hint")
	VocabTheme.style_button(_quiz_hint_btn, "ghost", VocabTheme.COL_GOLD, 14, 10)
	_quiz_hint_btn.pressed.connect(_on_spelling_hint)
	AudioDirector.register_button(_quiz_hint_btn)
	spell_ctrl_row.add_child(_quiz_hint_btn)

	var bk_btn := Button.new()
	bk_btn.custom_minimum_size = Vector2(78, 44)
	bk_btn.text = I18n.t("quiz.backspace")
	VocabTheme.style_button(bk_btn, "secondary", VocabTheme.COL_TEXT_PRIMARY, 14, 10)
	bk_btn.pressed.connect(_on_spelling_backspace)
	AudioDirector.register_button(bk_btn, true)
	spell_ctrl_row.add_child(bk_btn)

	var clr_btn := Button.new()
	clr_btn.custom_minimum_size = Vector2(74, 44)
	clr_btn.text = I18n.t("quiz.clear")
	VocabTheme.style_button(clr_btn, "ghost", VocabTheme.COL_TEXT_SECONDARY, 14, 10)
	clr_btn.pressed.connect(_on_spelling_clear)
	AudioDirector.register_button(clr_btn, true)
	spell_ctrl_row.add_child(clr_btn)

	_quiz_submit_btn = Button.new()
	_quiz_submit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quiz_submit_btn.custom_minimum_size = Vector2(0, 44)
	_quiz_submit_btn.text = I18n.t("quiz.submit")
	VocabTheme.style_button(_quiz_submit_btn, "primary", VocabTheme.COL_GOLD, 16, 10)
	_quiz_submit_btn.pressed.connect(_on_spelling_submit)
	AudioDirector.register_button(_quiz_submit_btn)
	spell_ctrl_row.add_child(_quiz_submit_btn)

	_quiz_feedback_panel = PanelContainer.new()
	_quiz_feedback_panel.visible = false
	root_box.add_child(_quiz_feedback_panel)

	var fb_v := VBoxContainer.new()
	fb_v.add_theme_constant_override("separation", 6)
	_quiz_feedback_panel.add_child(fb_v)

	_quiz_feedback_title = VocabTheme.make_label("", 18, VocabTheme.COL_TEXT_PRIMARY, true, true)
	fb_v.add_child(_quiz_feedback_title)

	_quiz_feedback_answer = VocabTheme.make_label("", 16, VocabTheme.COL_TEXT_PRIMARY, true, true)
	fb_v.add_child(_quiz_feedback_answer)

	_quiz_feedback_example = VocabTheme.make_label("", 15, VocabTheme.COL_TEXT_SECONDARY, false, true)
	fb_v.add_child(_quiz_feedback_example)

	_quiz_next_btn = Button.new()
	_quiz_next_btn.custom_minimum_size = Vector2(0, 44)
	VocabTheme.style_button(_quiz_next_btn, "primary", VocabTheme.COL_GOLD, 17, 12)
	_quiz_next_btn.pressed.connect(_on_next_question)
	AudioDirector.register_button(_quiz_next_btn)
	fb_v.add_child(_quiz_next_btn)


# ==============================================================================
# RESULT SCREEN
# ==============================================================================
func _build_result_screen() -> void:
	var pair := _make_scroll_page()
	_result_screen = pair[0]
	var root_box: VBoxContainer = pair[1]

	var top_panel := _register_surface(PanelContainer.new())
	top_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, Color(0.96, 0.73, 0.26, 0.55), 18, 2, 22, 18))
	root_box.add_child(top_panel)

	var top_v := VBoxContainer.new()
	top_v.add_theme_constant_override("separation", 12)
	top_panel.add_child(top_v)

	var head_row := HBoxContainer.new()
	head_row.alignment = BoxContainer.ALIGNMENT_CENTER
	head_row.add_theme_constant_override("separation", 14)
	top_v.add_child(head_row)

	var trophy := TextureRect.new()
	trophy.texture = TEX_TROPHY
	trophy.custom_minimum_size = Vector2(60, 60)
	trophy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	trophy.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head_row.add_child(trophy)

	_result_title_label = VocabTheme.make_label("", 28, VocabTheme.COL_GOLD, true, false)
	head_row.add_child(_result_title_label)

	_result_stat_grid = GridContainer.new()
	_result_stat_grid.columns = 4
	_result_stat_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_stat_grid.add_theme_constant_override("h_separation", 8)
	_result_stat_grid.add_theme_constant_override("v_separation", 8)
	top_v.add_child(_result_stat_grid)

	_result_score_value = _add_stat_tile(_result_stat_grid, I18n.t("result.score"), VocabTheme.COL_GOLD)
	_result_accuracy_value = _add_stat_tile(_result_stat_grid, I18n.t("result.accuracy"), VocabTheme.COL_EMERALD)
	_result_combo_value = _add_stat_tile(_result_stat_grid, I18n.t("result.combo"), VocabTheme.COL_SKY)
	_result_time_value = _add_stat_tile(_result_stat_grid, I18n.t("result.time"), VocabTheme.COL_TEXT_PRIMARY)

	_result_summary_label = VocabTheme.make_label("", 14, VocabTheme.COL_TEXT_SECONDARY, false, true, HORIZONTAL_ALIGNMENT_CENTER)
	top_v.add_child(_result_summary_label)

	_result_actions_grid = GridContainer.new()
	_result_actions_grid.columns = 3
	_result_actions_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_actions_grid.add_theme_constant_override("h_separation", 10)
	_result_actions_grid.add_theme_constant_override("v_separation", 10)
	top_v.add_child(_result_actions_grid)

	_result_retry_wrong_btn = Button.new()
	_result_retry_wrong_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_retry_wrong_btn.custom_minimum_size = Vector2(0, 48)
	VocabTheme.style_button(_result_retry_wrong_btn, "selected", VocabTheme.COL_CORAL, 15, 12)
	_result_retry_wrong_btn.pressed.connect(_on_retry_round_wrong)
	AudioDirector.register_button(_result_retry_wrong_btn)
	_result_actions_grid.add_child(_result_retry_wrong_btn)

	_result_play_again_btn = Button.new()
	_result_play_again_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_play_again_btn.custom_minimum_size = Vector2(0, 48)
	_result_play_again_btn.text = I18n.t("result.play_again")
	VocabTheme.style_button(_result_play_again_btn, "primary", VocabTheme.COL_GOLD, 16, 12)
	_result_play_again_btn.pressed.connect(_on_play_again)
	AudioDirector.register_button(_result_play_again_btn)
	_result_actions_grid.add_child(_result_play_again_btn)

	var home_btn := Button.new()
	home_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_btn.custom_minimum_size = Vector2(0, 48)
	home_btn.text = I18n.t("result.home")
	VocabTheme.style_button(home_btn, "secondary", VocabTheme.COL_SKY, 15, 12)
	home_btn.pressed.connect(_show_home)
	AudioDirector.register_button(home_btn)
	_result_actions_grid.add_child(home_btn)

	var list_panel := _register_surface(PanelContainer.new())
	list_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, VocabTheme.COL_PANEL_BORDER, 16, 1, 16, 14))
	root_box.add_child(list_panel)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	list_panel.add_child(lv)

	lv.add_child(VocabTheme.make_label(I18n.t("result.breakdown"), 16, VocabTheme.COL_TEXT_PRIMARY, true))

	_result_breakdown_list = VBoxContainer.new()
	_result_breakdown_list.add_theme_constant_override("separation", 6)
	lv.add_child(_result_breakdown_list)


func _add_stat_tile(parent: GridContainer, label_text: String, accent: Color) -> Label:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL_ALT, Color(0.32, 0.48, 0.72, 0.30), 12, 1, 10, 10))
	parent.add_child(box)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	box.add_child(v)

	v.add_child(VocabTheme.make_label(label_text, 12, VocabTheme.COL_TEXT_MUTED, false, false, HORIZONTAL_ALIGNMENT_CENTER))
	var val := VocabTheme.make_label("0", 22, accent, true, false, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(val)
	return val


# ==============================================================================
# WRONG-WORD REVIEW SCREEN
# ==============================================================================
func _build_review_screen() -> void:
	var pair := _make_scroll_page()
	_review_screen = pair[0]
	var root_box: VBoxContainer = pair[1]

	var head := _register_surface(PanelContainer.new())
	head.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, Color(0.96, 0.39, 0.45, 0.45), 16, 1, 18, 14))
	root_box.add_child(head)

	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 10)
	head.add_child(hv)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 10)
	hv.add_child(top_bar)

	var back_btn := Button.new()
	back_btn.text = I18n.t("review.back")
	back_btn.custom_minimum_size = Vector2(96, 40)
	VocabTheme.style_button(back_btn, "ghost", VocabTheme.COL_TEXT_PRIMARY, 14, 10)
	back_btn.pressed.connect(_show_home)
	AudioDirector.register_button(back_btn, true)
	top_bar.add_child(back_btn)

	var title := VocabTheme.make_label(I18n.t("review.title"), 22, VocabTheme.COL_TEXT_PRIMARY, true, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(title)

	_review_count_label = VocabTheme.make_label("", 14, VocabTheme.COL_TEXT_SECONDARY, false, true)
	hv.add_child(_review_count_label)

	_review_actions_row = HBoxContainer.new()
	_review_actions_row.add_theme_constant_override("separation", 8)
	hv.add_child(_review_actions_row)

	for item: Array in [
		["mixed", I18n.t("review.start_mixed"), "primary"],
		["meaning", I18n.t("review.start_meaning"), "secondary"],
		["spelling", I18n.t("review.start_spelling"), "secondary"],
	]:
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 44)
		btn.text = str(item[1])
		VocabTheme.style_button(btn, str(item[2]), VocabTheme.COL_GOLD, 15, 10)
		btn.pressed.connect(_start_wrong_review.bind(str(item[0])))
		AudioDirector.register_button(btn)
		_review_actions_row.add_child(btn)

	_review_list = VBoxContainer.new()
	_review_list.add_theme_constant_override("separation", 8)
	root_box.add_child(_review_list)


# ==============================================================================
# DICTIONARY / VOCABULARY SEARCH SCREEN
# ==============================================================================
func _build_dict_screen() -> void:
	var pair := _make_scroll_page()
	_dict_screen = pair[0]
	var root_box: VBoxContainer = pair[1]

	var head := _register_surface(PanelContainer.new())
	head.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, Color(0.22, 0.74, 0.97, 0.45), 16, 1, 18, 14))
	root_box.add_child(head)

	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 10)
	head.add_child(hv)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 10)
	hv.add_child(top_bar)

	var back_btn := Button.new()
	back_btn.text = I18n.t("dict.back")
	back_btn.custom_minimum_size = Vector2(96, 40)
	VocabTheme.style_button(back_btn, "ghost", VocabTheme.COL_TEXT_PRIMARY, 14, 10)
	back_btn.pressed.connect(_show_home)
	AudioDirector.register_button(back_btn, true)
	top_bar.add_child(back_btn)

	var title := VocabTheme.make_label(I18n.t("dict.title"), 22, VocabTheme.COL_TEXT_PRIMARY, true, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(title)

	_dict_search_input = LineEdit.new()
	_dict_search_input.placeholder_text = I18n.t("dict.placeholder")
	_dict_search_input.custom_minimum_size = Vector2(0, 44)
	_dict_search_input.clear_button_enabled = true
	VocabTheme.style_line_edit(_dict_search_input, 16)
	_dict_search_input.text_changed.connect(_on_dict_query_changed)
	hv.add_child(_dict_search_input)

	var filter_flow := HFlowContainer.new()
	filter_flow.add_theme_constant_override("h_separation", 6)
	filter_flow.add_theme_constant_override("v_separation", 6)
	hv.add_child(filter_flow)

	for item: Array in [
		["all", I18n.t("dict.filter.all")],
		["lv1", "Lv 1"],
		["lv2", "Lv 2"],
		["lv3", "Lv 3"],
		["lv4", "Lv 4"],
		["lv5", "Lv 5"],
		["mastered", I18n.t("dict.filter.mastered")],
		["wrong", I18n.t("dict.filter.wrong")],
	]:
		var f_id := str(item[0])
		var f_btn := Button.new()
		f_btn.text = str(item[1])
		f_btn.custom_minimum_size = Vector2(64, 34)
		f_btn.pressed.connect(_set_dict_filter.bind(f_id))
		AudioDirector.register_button(f_btn)
		filter_flow.add_child(f_btn)
		_dict_filter_buttons[f_id] = f_btn

	_dict_count_label = VocabTheme.make_label("", 13, VocabTheme.COL_TEXT_MUTED, false, true)
	hv.add_child(_dict_count_label)

	_dict_list = VBoxContainer.new()
	_dict_list.add_theme_constant_override("separation", 8)
	root_box.add_child(_dict_list)

	_dict_more_btn = Button.new()
	_dict_more_btn.text = I18n.t("dict.load_more")
	_dict_more_btn.custom_minimum_size = Vector2(0, 44)
	VocabTheme.style_button(_dict_more_btn, "secondary", VocabTheme.COL_SKY, 15, 10)
	_dict_more_btn.pressed.connect(_on_dict_load_more)
	AudioDirector.register_button(_dict_more_btn)
	root_box.add_child(_dict_more_btn)


# ==============================================================================
# PAUSE OVERLAY
# ==============================================================================
func _build_pause_overlay() -> void:
	_pause_overlay = ColorRect.new()
	_pause_overlay.color = Color(0.02, 0.04, 0.08, 0.78)
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.visible = false
	add_child(_pause_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(320, 0)
	card.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL, VocabTheme.COL_GOLD, 18, 2, 24, 22))
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)

	v.add_child(VocabTheme.make_label(I18n.t("pause.title"), 24, VocabTheme.COL_TEXT_PRIMARY, true, false, HORIZONTAL_ALIGNMENT_CENTER))

	var resume_btn := Button.new()
	resume_btn.custom_minimum_size = Vector2(0, 48)
	resume_btn.text = I18n.t("pause.resume")
	VocabTheme.style_button(resume_btn, "primary", VocabTheme.COL_GOLD, 16, 12)
	resume_btn.pressed.connect(_toggle_pause)
	AudioDirector.register_button(resume_btn)
	v.add_child(resume_btn)

	var restart_btn := Button.new()
	restart_btn.custom_minimum_size = Vector2(0, 46)
	restart_btn.text = I18n.t("pause.restart")
	VocabTheme.style_button(restart_btn, "secondary", VocabTheme.COL_SKY, 15, 12)
	restart_btn.pressed.connect(_restart_current_round)
	AudioDirector.register_button(restart_btn)
	v.add_child(restart_btn)

	var home_btn := Button.new()
	home_btn.custom_minimum_size = Vector2(0, 46)
	home_btn.text = I18n.t("pause.home")
	VocabTheme.style_button(home_btn, "ghost", VocabTheme.COL_TEXT_SECONDARY, 15, 12)
	home_btn.pressed.connect(_show_home)
	AudioDirector.register_button(home_btn, true)
	v.add_child(home_btn)


# ==============================================================================
# NAVIGATION & REFRESH
# ==============================================================================
func _set_active_screen(screen_name: String) -> void:
	_cancel_speech()
	_screen = screen_name
	_paused = false
	AudioDirector.set_game_paused(false)
	_pause_overlay.visible = false
	_home_screen.visible = screen_name == "home"
	_quiz_screen.visible = screen_name == "quiz"
	_result_screen.visible = screen_name == "result"
	_review_screen.visible = screen_name == "review"
	_dict_screen.visible = screen_name == "dictionary"
	var scroll := _active_scroll()
	if scroll != null:
		scroll.scroll_vertical = 0


func _active_scroll() -> ScrollContainer:
	match _screen:
		"home": return _home_screen as ScrollContainer
		"quiz": return _quiz_screen as ScrollContainer
		"result": return _result_screen as ScrollContainer
		"review": return _review_screen as ScrollContainer
		"dictionary": return _dict_screen as ScrollContainer
	return null


func _show_home() -> void:
	TuningStore.end_run()
	_set_active_screen("home")
	_refresh_home()


func _refresh_home() -> void:
	var total := maxi(1, _vocab.total_count())
	var mastered_set := SaveStore.get_mastered_set()
	var mastered := mastered_set.size()
	var pct := int(round(float(mastered) * 100.0 / float(total)))
	_home_mastery_label.text = I18n.t("home.mastery", {"mastered": mastered, "total": total, "percent": pct})
	_home_mastery_bar.max_value = float(total)
	_home_mastery_bar.value = float(mastered)

	var wrong_count := SaveStore.get_wrong_count()
	_home_stats_label.text = I18n.t("home.stats", {
		"score": SaveStore.get_total_score(),
		"rounds": SaveStore.get_rounds_completed(),
		"wrong": wrong_count,
	})
	_home_review_btn.text = I18n.t("home.review", {"count": wrong_count})

	for lv_id: int in _level_cards:
		var info: Dictionary = _level_cards[lv_id]
		var btn: Button = info.button
		var prog_lbl: Label = info.progress
		var accent: Color = info.accent
		var lv_total := _vocab.get_words_for_level(lv_id).size()
		var lv_mastered := _vocab.count_mastered_in_level(lv_id, mastered_set)
		prog_lbl.text = "%d / %d" % [lv_mastered, lv_total]
		VocabTheme.style_button(btn, "selected" if lv_id == _selected_level else "secondary", accent, 14, 14)

	for mode_id: String in _mode_buttons:
		var m_btn: Button = _mode_buttons[mode_id]
		VocabTheme.style_button(m_btn, "selected" if mode_id == _selected_mode else "secondary", VocabTheme.COL_GOLD, 14, 12)


func _select_level(level: int) -> void:
	_selected_level = clampi(level, 1, 5)
	SaveStore.set_selected_level(_selected_level)
	_refresh_home()


func _select_mode(mode: String) -> void:
	if mode in MODES:
		_selected_mode = mode
		SaveStore.set_selected_mode(mode)
		_refresh_home()


# ==============================================================================
# QUIZ FLOW
# ==============================================================================
func _start_selected_round() -> void:
	_start_quiz(_selected_level, _selected_mode, false, [])


func _start_wrong_review(mode: String = "mixed") -> void:
	var wrong_ids := SaveStore.get_wrong_ids()
	if wrong_ids.is_empty():
		return
	_start_quiz(0, mode, true, wrong_ids)


func _start_quiz(level: int, mode: String, review_only: bool, specific_wrong_ids: Array[int], seed_override: int = 0) -> void:
	TuningStore.begin_run(false)
	var round_len := clampi(int(round(float(TuningStore.get_value("gameplay.quiz.round_length", 10.0)))), 5, 20)
	var base_pts := int(round(float(TuningStore.get_value("gameplay.quiz.base_points", 100.0))))
	var combo_pts := int(round(float(TuningStore.get_value("gameplay.quiz.combo_bonus", 25.0))))
	var hint_pen := int(round(float(TuningStore.get_value("gameplay.quiz.hint_penalty", 30.0))))

	var wrong_pool := specific_wrong_ids if not specific_wrong_ids.is_empty() else SaveStore.get_wrong_ids()
	var questions := _vocab.build_round_questions(
		level,
		mode,
		round_len,
		SaveStore.get_mastered_set(),
		wrong_pool,
		review_only,
		seed_override
	)
	if questions.is_empty():
		_show_home()
		return
	_session.start(level, mode, questions, review_only, base_pts, combo_pts, hint_pen)
	_set_active_screen("quiz")
	_render_current_question()


func _restart_current_round() -> void:
	_start_quiz(_session.level, _session.mode, _session.review_only, SaveStore.get_wrong_ids() if _session.review_only else [])


func _toggle_pause() -> void:
	if _screen != "quiz":
		return
	_paused = not _paused
	if _paused:
		_cancel_speech()
	_pause_overlay.visible = _paused
	AudioDirector.set_game_paused(_paused)


func _render_current_question() -> void:
	var q := _session.current_question()
	if q.is_empty():
		_finish_round()
		return
	_cancel_speech()

	if _session.review_only:
		_quiz_level_label.text = I18n.t("quiz.review_tag")
	else:
		_quiz_level_label.text = I18n.t("level.%d" % _session.level)
	_quiz_progress_label.text = I18n.t("quiz.progress", {
		"current": _session.current_index + 1,
		"total": _session.total_questions(),
	})
	_update_quiz_score_hud()
	_quiz_progress_bar.max_value = float(maxi(1, _session.total_questions()))
	_quiz_progress_bar.value = float(_session.current_index + (1 if _session.answered_current else 0))

	var q_type := str(q.type)
	_quiz_mode_badge.text = "%s ・ %s" % [I18n.t("mode." + q_type), I18n.t("level.%d" % int(q.level))]
	_quiz_prompt_title.text = I18n.t("quiz.prompt." + q_type)
	_quiz_feedback_panel.visible = false

	if q_type == "meaning":
		_quiz_main_text.text = str(q.word)
		VocabTheme.apply_font_size(_quiz_main_text, 34)
		_quiz_sub_text.text = "(%s)" % str(q.pos)
		_quiz_sub_text.visible = true
		_quiz_options_box.visible = true
		_quiz_spelling_box.visible = false
		_bind_choice_options(q.options as Array)
	elif q_type == "cloze":
		_quiz_main_text.text = str(q.cloze_sentence)
		VocabTheme.apply_font_size(_quiz_main_text, 21)
		_quiz_sub_text.text = "(%s) %s" % [str(q.pos), str(q.zh)]
		_quiz_sub_text.visible = true
		_quiz_options_box.visible = true
		_quiz_spelling_box.visible = false
		_bind_choice_options(q.options as Array)
	else:
		_quiz_main_text.text = "%s (%s)" % [str(q.zh), str(q.pos)]
		VocabTheme.apply_font_size(_quiz_main_text, 26)
		_quiz_sub_text.text = str(q.cloze_sentence)
		_quiz_sub_text.visible = true
		_quiz_options_box.visible = false
		_quiz_spelling_box.visible = true
		_setup_spelling_controls(q)

	(_quiz_screen as ScrollContainer).scroll_vertical = 0


func _update_quiz_score_hud() -> void:
	var txt := I18n.t("quiz.score", {"score": _session.score})
	if _session.combo >= 2:
		txt += " ・ " + I18n.t("quiz.combo", {"combo": _session.combo})
	_quiz_score_label.text = txt


func _on_speak_menu_selected(item_id: int) -> void:
	var q := _session.current_question()
	if q.is_empty():
		return
	var speech_text := str(q.word)
	if item_id == 1:
		if not _session.answered_current and str(q.type) in ["cloze", "spelling"]:
			speech_text = str(q.cloze_sentence).replace("________", "…")
		else:
			speech_text = str(q.example)
	_speak_english(speech_text)


func _speak_english(text: String) -> void:
	var clean_text := text.strip_edges()
	if clean_text.is_empty():
		return
	if not OS.has_feature("web"):
		push_warning("English text-to-speech is available in the web version.")
		return
	var js := """
	(() => {
		if (!("speechSynthesis" in window) || typeof SpeechSynthesisUtterance === "undefined") return false;
		const utterance = new SpeechSynthesisUtterance(%s);
		const voices = window.speechSynthesis.getVoices();
		const preferences = ["en-HK", "en-GB", "en-US", "en-AU"];
		let selected = null;
		for (const language of preferences) {
			selected = voices.find((voice) => voice.lang.toLowerCase() === language.toLowerCase());
			if (selected) break;
		}
		if (selected) {
			utterance.voice = selected;
			utterance.lang = selected.lang;
		} else {
			utterance.lang = "en-GB";
		}
		utterance.rate = 0.9;
		window.speechSynthesis.cancel();
		window.speechSynthesis.speak(utterance);
		return true;
	})()
	""" % JSON.stringify(clean_text)
	var started: Variant = JavaScriptBridge.eval(js, true)
	if started == false:
		push_warning("This browser does not support speech synthesis.")


func _cancel_speech() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("if (window.speechSynthesis) window.speechSynthesis.cancel();", true)


func _bind_choice_options(options: Array) -> void:
	var prefixes := ["A", "B", "C", "D"]
	for idx: int in _quiz_option_buttons.size():
		var btn: Button = _quiz_option_buttons[idx]
		if idx < options.size():
			var opt: Dictionary = options[idx]
			var sub := str(opt.get("sublabel", ""))
			var suffix := " (%s)" % sub if not sub.is_empty() else ""
			btn.text = "%s.  %s%s" % [prefixes[idx], str(opt.label), suffix]
			btn.visible = true
			btn.disabled = false
			VocabTheme.style_button(btn, "secondary", VocabTheme.COL_SKY, 17, 12)
		else:
			btn.visible = false


func _setup_spelling_controls(q: Dictionary) -> void:
	_spelling_chars.clear()
	_spelling_used_tiles.clear()
	_letter_tile_buttons.clear()
	for child: Node in _quiz_spelling_tiles_grid.get_children():
		child.queue_free()

	var bank: Array = q.letter_bank
	for idx: int in bank.size():
		var letter := str(bank[idx]).to_upper()
		var tile := Button.new()
		tile.text = letter
		tile.custom_minimum_size = Vector2(0, 44)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		VocabTheme.style_button(tile, "tile", VocabTheme.COL_SKY, 18, 10)
		tile.pressed.connect(_on_letter_tile_pressed.bind(idx, str(bank[idx])))
		AudioDirector.register_button(tile)
		_quiz_spelling_tiles_grid.add_child(tile)
		_letter_tile_buttons.append(tile)

	_quiz_hint_btn.disabled = false
	_quiz_hint_btn.text = I18n.t("quiz.hint")
	_quiz_submit_btn.disabled = false
	_refresh_spelling_display()


func _refresh_spelling_display() -> void:
	var q := _session.current_question()
	if q.is_empty():
		return
	var target_len := str(q.word).length()
	var slots: PackedStringArray = []
	for i: int in target_len:
		if i < _spelling_chars.size():
			slots.append(_spelling_chars[i].to_upper())
		else:
			slots.append("_")
	_quiz_spelling_slots.text = " ".join(slots)
	_quiz_spelling_sub.text = I18n.t("quiz.spelling_hint_len", {"count": target_len})


func _on_letter_tile_pressed(tile_index: int, ch: String) -> void:
	if _session.answered_current:
		return
	var q := _session.current_question()
	if q.is_empty() or _spelling_chars.size() >= str(q.word).length():
		return
	if tile_index < 0 or tile_index >= _letter_tile_buttons.size():
		return
	if _letter_tile_buttons[tile_index].disabled:
		return
	_letter_tile_buttons[tile_index].disabled = true
	_spelling_chars.append(ch.to_lower())
	_spelling_used_tiles.append(tile_index)
	_refresh_spelling_display()


func _append_typed_char(ch: String) -> void:
	var q := _session.current_question()
	if q.is_empty() or _spelling_chars.size() >= str(q.word).length():
		return
	var lower := ch.to_lower()
	var matched_tile := -1
	var bank: Array = q.letter_bank
	for idx: int in bank.size():
		if idx < _letter_tile_buttons.size() and not _letter_tile_buttons[idx].disabled and str(bank[idx]).to_lower() == lower:
			matched_tile = idx
			break
	if matched_tile >= 0:
		_letter_tile_buttons[matched_tile].disabled = true
	_spelling_chars.append(lower)
	_spelling_used_tiles.append(matched_tile)
	_refresh_spelling_display()


func _on_spelling_backspace() -> void:
	if _session.answered_current or _spelling_chars.is_empty():
		return
	_spelling_chars.pop_back()
	var tile_idx: int = _spelling_used_tiles.pop_back()
	if tile_idx >= 0 and tile_idx < _letter_tile_buttons.size():
		_letter_tile_buttons[tile_idx].disabled = false
	_refresh_spelling_display()


func _on_spelling_clear() -> void:
	if _session.answered_current:
		return
	_spelling_chars.clear()
	_spelling_used_tiles.clear()
	for btn: Button in _letter_tile_buttons:
		btn.disabled = false
	_refresh_spelling_display()


func _on_spelling_hint() -> void:
	if _session.answered_current:
		return
	var prefix := _session.use_spelling_hint()
	if prefix.is_empty():
		return
	_on_spelling_clear()
	for idx: int in prefix.length():
		_append_typed_char(prefix.substr(idx, 1))
	_quiz_hint_btn.text = I18n.t("quiz.hint_used", {"shown": prefix.length()})


func _on_option_chosen(option_index: int) -> void:
	if _session.answered_current:
		return
	var outcome := _session.submit_choice(option_index)
	if outcome.is_empty():
		return
	var q := _session.current_question()
	var correct_idx := int(q.correct_index)
	for idx: int in _quiz_option_buttons.size():
		var btn: Button = _quiz_option_buttons[idx]
		btn.disabled = true
		if idx == correct_idx:
			VocabTheme.style_button(btn, "correct", VocabTheme.COL_EMERALD, 17, 12)
		elif idx == option_index and not bool(outcome.correct):
			VocabTheme.style_button(btn, "wrong", VocabTheme.COL_CORAL, 17, 12)
	_handle_answer_outcome(q, outcome)


func _on_spelling_submit() -> void:
	if _session.answered_current or _spelling_chars.is_empty():
		return
	var typed := "".join(_spelling_chars)
	var outcome := _session.submit_spelling(typed)
	if outcome.is_empty():
		return
	_quiz_hint_btn.disabled = true
	_quiz_submit_btn.disabled = true
	for btn: Button in _letter_tile_buttons:
		btn.disabled = true
	_handle_answer_outcome(_session.current_question(), outcome)


func _handle_answer_outcome(q: Dictionary, outcome: Dictionary) -> void:
	var is_correct := bool(outcome.correct)
	var persist := SaveStore.record_answer(int(q.word_id), is_correct)
	if bool(persist.newly_mastered):
		_session.newly_mastered_count += 1
	_session.last_cleared_wrong = bool(persist.cleared_wrong)

	AudioDirector.play_cue("score.reward" if is_correct else "enemy.impact")
	_update_quiz_score_hud()
	_quiz_progress_bar.value = float(_session.current_index + 1)

	if is_correct:
		_quiz_feedback_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(Color(0.067, 0.243, 0.180, 0.96), VocabTheme.COL_EMERALD, 14, 2, 16, 10))
		var key := "quiz.feedback.correct_review" if _session.last_cleared_wrong else "quiz.feedback.correct"
		_quiz_feedback_title.text = I18n.t(key, {"points": int(outcome.points)})
		_quiz_feedback_title.add_theme_color_override("font_color", VocabTheme.COL_EMERALD)
	else:
		_quiz_feedback_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(Color(0.286, 0.086, 0.125, 0.96), VocabTheme.COL_CORAL, 14, 2, 16, 10))
		_quiz_feedback_title.text = I18n.t("quiz.feedback.wrong")
		_quiz_feedback_title.add_theme_color_override("font_color", VocabTheme.COL_CORAL)

	_quiz_feedback_answer.text = I18n.t("quiz.feedback.answer", {
		"word": str(q.word),
		"pos": str(q.pos),
		"zh": str(q.zh),
	})
	_quiz_feedback_example.text = I18n.t("quiz.feedback.example", {"example": str(q.example)})
	_quiz_next_btn.text = I18n.t("quiz.finish") if _session.is_last_question() else I18n.t("quiz.next")
	_quiz_feedback_panel.visible = true

	if not bool(TuningStore.get_value("ui.reduced_motion", false)):
		_quiz_feedback_panel.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(_quiz_feedback_panel, "modulate:a", 1.0, 0.18)


func _on_next_question() -> void:
	TuningStore.apply_boundary("NEXT_ACTION")
	_session.set_hint_penalty(int(round(float(TuningStore.get_value("gameplay.quiz.hint_penalty", 30.0)))))
	if _session.advance():
		_render_current_question()
	else:
		_finish_round()


func _finish_round() -> void:
	TuningStore.end_run()
	var summary := _session.get_summary()
	SaveStore.record_round_summary(summary)
	AudioDirector.play_cue("game.victory" if int(summary.accuracy) >= 60 else "game.defeat")
	_set_active_screen("result")

	if bool(summary.review_only):
		_result_title_label.text = I18n.t("result.title.review")
	elif int(summary.accuracy) == 100:
		_result_title_label.text = I18n.t("result.title.perfect")
	elif int(summary.accuracy) >= 80:
		_result_title_label.text = I18n.t("result.title.great")
	else:
		_result_title_label.text = I18n.t("result.title.good")

	_result_score_value.text = str(int(summary.score))
	_result_accuracy_value.text = "%d%%" % int(summary.accuracy)
	_result_combo_value.text = "×%d" % int(summary.max_combo)
	_result_time_value.text = "%ds" % int(round(float(summary.duration)))
	_result_summary_label.text = I18n.t("result.summary_line", {
		"correct": int(summary.correct),
		"total": int(summary.total),
		"newly_mastered": int(summary.newly_mastered),
		"career": SaveStore.get_total_score(),
	})

	var wrong_in_round: Array = summary.wrong_ids
	_result_retry_wrong_btn.visible = not wrong_in_round.is_empty()
	_result_retry_wrong_btn.text = I18n.t("result.retry_wrong", {"count": wrong_in_round.size()})

	for child: Node in _result_breakdown_list.get_children():
		child.queue_free()
	for entry: Dictionary in _session.history:
		var ok := bool(entry.correct)
		var row_panel := PanelContainer.new()
		var border := VocabTheme.COL_EMERALD if ok else VocabTheme.COL_CORAL
		row_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL_ALT, border, 10, 1, 12, 8))
		_result_breakdown_list.add_child(row_panel)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)

		var mark := VocabTheme.make_label("✓" if ok else "✗", 18, border, true)
		mark.custom_minimum_size = Vector2(22, 0)
		row.add_child(mark)

		var txt := VocabTheme.make_label("%s (%s) — %s" % [str(entry.word), str(entry.pos), str(entry.zh)], 15, VocabTheme.COL_TEXT_PRIMARY, ok, true)
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(txt)

		var pts := VocabTheme.make_label("+%d" % int(entry.points) if ok else I18n.t("dict.status.wrong"), 13, border, true)
		row.add_child(pts)


func _on_retry_round_wrong() -> void:
	if _session.wrong_word_ids_in_round.is_empty():
		return
	_start_quiz(0, "mixed", true, _session.wrong_word_ids_in_round.duplicate())


func _on_play_again() -> void:
	if _session.review_only:
		var ids := SaveStore.get_wrong_ids()
		if ids.is_empty():
			_show_home()
		else:
			_start_quiz(0, _session.mode, true, ids)
	else:
		_start_quiz(_session.level, _session.mode, false, [])


# ==============================================================================
# WRONG-WORD REVIEW HUB
# ==============================================================================
func _show_review() -> void:
	_set_active_screen("review")
	_refresh_review_list()


func _refresh_review_list() -> void:
	var wrong_ids := SaveStore.get_wrong_ids()
	_review_actions_row.visible = not wrong_ids.is_empty()
	_review_count_label.text = I18n.t("review.empty") if wrong_ids.is_empty() else I18n.t("review.count", {"count": wrong_ids.size()})

	for child: Node in _review_list.get_children():
		child.queue_free()

	for wid: int in wrong_ids:
		var entry := _vocab.get_word_by_id(wid)
		if entry.is_empty():
			continue
		var card := _build_word_card(entry, true)
		_review_list.add_child(card)


# ==============================================================================
# DICTIONARY SEARCH
# ==============================================================================
func _show_dictionary() -> void:
	_dict_limit = DICT_PAGE_SIZE
	_set_active_screen("dictionary")
	_refresh_dictionary()


func _set_dict_filter(filter_id: String) -> void:
	_dict_filter = filter_id
	_dict_limit = DICT_PAGE_SIZE
	_refresh_dictionary()


func _on_dict_query_changed(new_text: String) -> void:
	_dict_query = new_text
	_dict_limit = DICT_PAGE_SIZE
	_refresh_dictionary()


func _on_dict_load_more() -> void:
	_dict_limit += DICT_PAGE_SIZE
	_refresh_dictionary()


func _refresh_dictionary() -> void:
	for f_id: String in _dict_filter_buttons:
		var btn: Button = _dict_filter_buttons[f_id]
		VocabTheme.style_button(btn, "selected" if f_id == _dict_filter else "ghost", VocabTheme.COL_SKY, 13, 10)

	var mastered_set := SaveStore.get_mastered_set()
	var wrong_ids := SaveStore.get_wrong_ids()
	var matches := _vocab.search(_dict_query, _dict_filter, mastered_set, wrong_ids)
	var shown := mini(_dict_limit, matches.size())
	_dict_count_label.text = I18n.t("dict.count", {
		"shown": shown,
		"matched": matches.size(),
		"total": _vocab.total_count(),
	})

	for child: Node in _dict_list.get_children():
		child.queue_free()

	if matches.is_empty():
		var empty_panel := PanelContainer.new()
		empty_panel.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL_ALT, VocabTheme.COL_PANEL_BORDER, 14, 1, 18, 18))
		empty_panel.add_child(VocabTheme.make_label(I18n.t("dict.empty"), 15, VocabTheme.COL_TEXT_SECONDARY, false, true, HORIZONTAL_ALIGNMENT_CENTER))
		_dict_list.add_child(empty_panel)
	else:
		for i: int in shown:
			_dict_list.add_child(_build_word_card(matches[i], false))

	_dict_more_btn.visible = shown < matches.size()


func _build_word_card(entry: Dictionary, show_mark_mastered: bool) -> PanelContainer:
	var wid := int(entry.id)
	var lv := int(entry.level)
	var meta := _vocab.get_level_meta(lv)
	var accent: Color = meta.accent

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", VocabTheme.make_panel_style(VocabTheme.COL_PANEL_ALT, Color(accent.r, accent.g, accent.b, 0.35), 14, 1, 14, 10))

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)

	var word_lbl := VocabTheme.make_label("%s  (%s)" % [str(entry.word), str(entry.pos)], 18, VocabTheme.COL_TEXT_PRIMARY, true)
	word_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(word_lbl)

	var lv_lbl := VocabTheme.make_label("Lv%d %s" % [lv, str(meta.name)], 12, accent, true)
	top.add_child(lv_lbl)

	if SaveStore.is_wrong(wid):
		top.add_child(VocabTheme.make_label("・" + I18n.t("dict.status.wrong"), 12, VocabTheme.COL_CORAL, true))
	elif SaveStore.is_mastered(wid):
		top.add_child(VocabTheme.make_label("・" + I18n.t("dict.status.mastered"), 12, VocabTheme.COL_EMERALD, true))

	v.add_child(VocabTheme.make_label(str(entry.zh), 15, VocabTheme.COL_GOLD, false, true))
	v.add_child(VocabTheme.make_label(str(entry.example), 13, VocabTheme.COL_TEXT_SECONDARY, false, true))

	if show_mark_mastered:
		var action_row := HBoxContainer.new()
		action_row.alignment = BoxContainer.ALIGNMENT_END
		v.add_child(action_row)
		var done_btn := Button.new()
		done_btn.text = I18n.t("review.mark_mastered")
		done_btn.custom_minimum_size = Vector2(110, 32)
		VocabTheme.style_button(done_btn, "ghost", VocabTheme.COL_EMERALD, 13, 8)
		done_btn.pressed.connect(func() -> void:
			SaveStore.mark_mastered(wid)
			_refresh_review_list()
		)
		AudioDirector.register_button(done_btn)
		action_row.add_child(done_btn)

	return card


# ==============================================================================
# RESPONSIVE LAYOUT & TUNING
# ==============================================================================
func _apply_responsive_layout() -> void:
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return

	var insets := _read_safe_insets()
	var margin_l := maxi(14, int(insets.left) + 12)
	var margin_r := maxi(14, int(insets.right) + 12)
	var margin_t := maxi(14, int(insets.top) + 12)
	var margin_b := maxi(14, int(insets.bottom) + 12)

	_safe_margin.add_theme_constant_override("margin_left", margin_l)
	_safe_margin.add_theme_constant_override("margin_right", margin_r)
	_safe_margin.add_theme_constant_override("margin_top", margin_t)
	_safe_margin.add_theme_constant_override("margin_bottom", margin_b)

	var avail_w := maxf(280.0, vp.x - float(margin_l + margin_r))
	var avail_h := maxf(360.0, vp.y - float(margin_t + margin_b))
	var shell_w := minf(avail_w, 920.0)
	_shell_box.custom_minimum_size = Vector2(shell_w, avail_h)

	var phone := avail_w < 600.0
	var tablet := avail_w >= 600.0 and avail_w < 960.0
	VocabTheme.set_ui_scale(1.22 if phone else (1.10 if tablet else 1.0), self)
	if _level_grid != null:
		_level_grid.columns = 2 if phone else (3 if tablet else 5)
	if _mode_grid != null:
		_mode_grid.columns = 2 if phone or tablet else 4
		for mode_id: String in _mode_buttons:
			var mode_button: Button = _mode_buttons[mode_id]
			mode_button.text = I18n.t("mode." + mode_id) if phone else "%s\n%s" % [I18n.t("mode." + mode_id), I18n.t("mode." + mode_id + ".desc")]
	if _home_sub_actions != null:
		_home_sub_actions.columns = 1 if phone else 2
	if _quiz_spelling_tiles_grid != null:
		_quiz_spelling_tiles_grid.columns = 5 if phone else 7
	if _quiz_hud_grid != null:
		_quiz_hud_grid.columns = 2 if phone else 4
	if _result_stat_grid != null:
		_result_stat_grid.columns = 2 if avail_w < 960.0 else 4
	if _result_actions_grid != null:
		_result_actions_grid.columns = 1 if phone else (2 if tablet else 3)


func _font_scale_for_width(width: float) -> float:
	if width < 600.0:
		return 1.22
	if width < 960.0:
		return 1.10
	return 1.0


func _read_safe_insets() -> Dictionary:
	var result := {"top": 0, "right": 0, "bottom": 0, "left": 0}
	if not OS.has_feature("web"):
		return result
	var raw: Variant = JavaScriptBridge.eval("JSON.stringify(window.__manusSafeInsets || {})")
	if raw is String and not raw.is_empty():
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			for key: String in result:
				result[key] = clampi(int(parsed.get(key, 0)), 0, 120)
	return result


func _on_tuning_changed(id: String, _requested: Variant, _active: Variant) -> void:
	if id == "ui.hud.opacity":
		_apply_opacity_tuning()
	elif id == "gameplay.quiz.hint_penalty":
		_session.set_hint_penalty(int(round(float(TuningStore.get_value("gameplay.quiz.hint_penalty", 30.0)))))


func _apply_opacity_tuning() -> void:
	var opacity := clampf(float(TuningStore.get_value("ui.hud.opacity", 0.94)), 0.6, 1.0)
	for surface: PanelContainer in _panel_surfaces:
		if is_instance_valid(surface):
			surface.self_modulate = Color(1.0, 1.0, 1.0, opacity)


func _on_progress_changed() -> void:
	if _screen == "home":
		_refresh_home()
