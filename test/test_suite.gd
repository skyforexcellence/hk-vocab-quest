extends Node

var _failures := PackedStringArray()
var _checks := 0
var _i18n: Node
var _tuning: Node
var _save_store: Node
var _audio: Node
var _saved_user_files: Dictionary = {}


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for path: String in [SaveStore.SAVE_PATH]:
		_saved_user_files[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	_i18n = get_tree().root.get_node_or_null("I18n")
	_tuning = get_tree().root.get_node_or_null("TuningStore")
	_save_store = get_tree().root.get_node_or_null("SaveStore")
	_audio = get_tree().root.get_node_or_null("AudioDirector")
	_save_store.call("reset_progress")
	for item: Array in [
		[_i18n, "I18n"], [_tuning, "TuningStore"],
		[_save_store, "SaveStore"], [_audio, "AudioDirector"],
	]:
		_check(item[0] != null, "%s autoload must exist" % item[1])

	_test_locale_pinned_zh_hant()
	_test_vocab_dataset_2000()
	_test_quiz_session_and_modes()
	_test_save_store_persistence()
	_test_tuning_schema_and_integrity()
	_test_audio_architecture()
	_test_assets_and_fonts()
	await _test_runtime_scene()

	_audio.call("release_streams")
	await get_tree().process_frame
	_restore_user_files()
	if _failures.is_empty():
		print("[vocab-quest-tests] PASS: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure: String in _failures:
		push_error("[vocab-quest-tests] " + failure)
	print("[vocab-quest-tests] FAIL: %d failures across %d checks" % [_failures.size(), _checks])
	get_tree().quit(1)


func _restore_user_files() -> void:
	for path: String in _saved_user_files:
		var original: Variant = _saved_user_files[path]
		if original == null:
			if FileAccess.file_exists(path):
				_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "test fixture must be removed: " + path)
		else:
			var file := FileAccess.open(path, FileAccess.WRITE)
			_check(file != null, "original user file must be writable: " + path)
			if file != null:
				file.store_buffer(original)
				file.close()


func _test_locale_pinned_zh_hant() -> void:
	_check(str(_i18n.call("get_locale")) == "zh-Hant", "locale must be pinned to zh-Hant")
	_check(str(_i18n.call("t", "app.title")) == "Vocab Quest 詞彙闖關", "zh-Hant title must resolve")
	_check((_i18n.call("catalog_keys", "zh-Hant") as Array).size() >= 60, "zh-Hant catalog must cover all UI keys")


func _test_vocab_dataset_2000() -> void:
	var vocab := VocabStore.new()
	_check(vocab.is_loaded(), "vocab dataset must load")
	_check(vocab.total_count() == 2000, "vocab dataset must contain exactly 2000 words (got %d)" % vocab.total_count())
	var seen_words := {}
	for lv: int in range(1, 6):
		var lv_words := vocab.get_words_for_level(lv)
		_check(lv_words.size() == 400, "level %d must have exactly 400 words (got %d)" % [lv, lv_words.size()])
		for entry: Dictionary in lv_words:
			var w := str(entry.word)
			_check(not seen_words.has(w), "duplicate word found: " + w)
			seen_words[w] = true
			var cloze := VocabStore.make_cloze_sentence(str(entry.example), w)
			_check(cloze.contains("________"), "cloze must mask target word: " + w)
	var hits := vocab.search("school", "all")
	_check(hits.size() >= 1, "dictionary search must match English words")


func _test_quiz_session_and_modes() -> void:
	var vocab := VocabStore.new()
	for mode: String in ["meaning", "cloze", "spelling", "mixed"]:
		var qs := vocab.build_round_questions(1, mode, 10, {}, [], false, 12345)
		_check(qs.size() == 10, "mode %s must build 10 questions" % mode)
		for q: Dictionary in qs:
			if str(q.type) in ["meaning", "cloze"]:
				_check((q.options as Array).size() == 4, "choice question must have 4 options")
			else:
				_check((q.letter_bank as Array).size() >= str(q.word).length(), "spelling letter bank must cover target word")

	var session := QuizSession.new()
	var qs := vocab.build_round_questions(2, "meaning", 5, {}, [], false, 42)
	session.start(2, "meaning", qs, false, 100, 25, 30)
	var first_q := session.current_question()
	var res1 := session.submit_choice(int(first_q.correct_index))
	_check(bool(res1.correct) and int(res1.points) == 100, "first correct answer must award base points")
	_check(session.advance(), "advance after Q1 must succeed")
	var second_q := session.current_question()
	var res2 := session.submit_choice(int(second_q.correct_index))
	_check(bool(res2.correct) and int(res2.points) == 125 and session.combo == 2, "second consecutive correct must add combo bonus")
	_check(session.advance(), "advance after Q2 must succeed")
	var third_q := session.current_question()
	var wrong_idx := (int(third_q.correct_index) + 1) % 4
	var res3 := session.submit_choice(wrong_idx)
	_check(not bool(res3.correct) and session.combo == 0 and int(third_q.word_id) in session.wrong_word_ids_in_round, "wrong answer must reset combo and record wrong word")


func _test_save_store_persistence() -> void:
	_save_store.call("reset_progress")
	var r1: Dictionary = _save_store.call("record_answer", 10, false)
	_check(not bool(r1.newly_mastered) and bool(_save_store.call("is_wrong", 10)), "wrong answer must add to wrong list")
	var r2: Dictionary = _save_store.call("record_answer", 10, true)
	_check(bool(r2.newly_mastered) and bool(r2.cleared_wrong) and not bool(_save_store.call("is_wrong", 10)), "correct answer must master word and clear wrong list")
	_save_store.call("record_round_summary", {"level": 1, "mode": "mixed", "score": 850, "correct": 8, "total": 10, "max_combo": 5, "duration": 42.0, "review_only": false})
	_save_store.call("_load")
	_check(int(_save_store.call("get_total_score")) == 850, "total score must survive reload")
	_check(bool(_save_store.call("is_mastered", 10)), "mastered words must survive reload")


func _test_tuning_schema_and_integrity() -> void:
	var settings: Array = _tuning.call("get_settings")
	_check(settings.size() == 10, "tuning schema must expose 10 vocab-quest controls")
	_tuning.call("end_run")
	_tuning.call("reset_defaults")
	_check(not bool(_tuning.call("set_value", "gameplay.quiz.round_length", 999.0)), "out-of-range round_length must be rejected")
	_check(bool(_tuning.call("set_value", "gameplay.quiz.round_length", 15.0)), "valid NEXT_RUN round_length must be accepted")
	_check(is_equal_approx(float(_tuning.call("get_active_value", "gameplay.quiz.round_length")), 10.0), "NEXT_RUN setting must stay deferred until run start")
	_tuning.call("begin_run", false)
	_check(is_equal_approx(float(_tuning.call("get_active_value", "gameplay.quiz.round_length")), 15.0), "NEXT_RUN setting must apply on begin_run")
	_tuning.call("end_run")
	_tuning.call("reset_defaults")


func _test_audio_architecture() -> void:
	for bus_name: String in ["Master", "Music", "SFX", "UI"]:
		_check(AudioServer.get_bus_index(bus_name) >= 0, "missing audio bus: " + bus_name)
	_check(not bool(_audio.call("play_cue", "ui.confirm")), "unassigned audio cue must be silent and safe")


func _test_assets_and_fonts() -> void:
	for path: String in [
		"res://assets/art/backdrop.png",
		"res://assets/art/badge_trophy.png",
		"res://assets/art/badge_book.png",
		"res://assets/art/tier_1.png",
		"res://assets/art/tier_2.png",
		"res://assets/art/tier_3.png",
		"res://assets/art/tier_4.png",
		"res://assets/art/tier_5.png",
		"res://assets/share/favicon.png",
		"res://assets/share/og.png",
		"res://assets/fonts/NotoSansTC-VF.subset.woff2",
	]:
		_check(ResourceLoader.exists(path), "required asset missing: " + path)

	var font := load("res://assets/template/fonts/ui_regular.tres") as Font
	_check(font != null, "ui_regular font must load")
	if font == null:
		return

	var missing := PackedInt32Array()
	var seen := {}
	for key: String in _i18n.call("catalog_keys", "zh-Hant"):
		var s := str(_i18n.call("t", key))
		for idx: int in s.length():
			var cp := s.unicode_at(idx)
			if cp >= 32 and not font.has_char(cp) and not seen.has(cp):
				seen[cp] = true
				missing.append(cp)

	var vocab := VocabStore.new()
	for lv: int in range(1, 6):
		for entry: Dictionary in vocab.get_words_for_level(lv):
			var zh := str(entry.zh)
			for idx: int in zh.length():
				var cp := zh.unicode_at(idx)
				if cp >= 32 and not font.has_char(cp) and not seen.has(cp):
					seen[cp] = true
					missing.append(cp)

	_check(missing.is_empty(), "bundled font missing codepoints across UI + 2000 vocab entries: %s" % [missing])


func _test_runtime_scene() -> void:
	_save_store.call("reset_progress")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene must load")
	if packed == null:
		return
	var instance := packed.instantiate()
	get_tree().root.add_child(instance)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(bool((instance.get("_home_screen") as Control).visible), "home screen must be visible on boot")
	_check(not instance.has_method("_open_tuning"), "no duplicate tuning panel in main")

	instance.call("_select_level", 3)
	instance.call("_select_mode", "mixed")
	instance.call("_start_selected_round")
	await get_tree().process_frame
	_check(bool((instance.get("_quiz_screen") as Control).visible), "starting a round must show quiz screen")

	# Answer through a full round to verify result screen
	var session: QuizSession = instance.get("_session")
	while not session.finished:
		var q := session.current_question()
		if str(q.type) in ["meaning", "cloze"]:
			instance.call("_on_option_chosen", int(q.correct_index))
		else:
			var word := str(q.word)
			for i: int in word.length():
				instance.call("_append_typed_char", word.substr(i, 1))
			instance.call("_on_spelling_submit")
		instance.call("_on_next_question")
	await get_tree().process_frame
	_check(bool((instance.get("_result_screen") as Control).visible), "completing round must show result screen")

	instance.call("_show_dictionary")
	await get_tree().process_frame
	_check(bool((instance.get("_dict_screen") as Control).visible), "dictionary screen must open")

	instance.call("_show_review")
	await get_tree().process_frame
	_check(bool((instance.get("_review_screen") as Control).visible), "review screen must open")

	instance.call("_show_home")
	await get_tree().process_frame
	_check(bool((instance.get("_home_screen") as Control).visible), "home screen must return cleanly")

	instance.queue_free()
	await get_tree().process_frame


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
