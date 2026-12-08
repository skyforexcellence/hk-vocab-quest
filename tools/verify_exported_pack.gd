extends SceneTree

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	_check(ProjectSettings.get_setting("application/config/name") == "Vocab Quest 詞彙闖關", "exported identity")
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
		"res://assets/fonts/NotoSansTC-VF.subset.woff2",
		"res://assets/template/fonts/Figtree-VF.subset.woff2",
	]:
		_check(ResourceLoader.exists(path), "pack resource: " + path)
	_check(FileAccess.file_exists("res://data/vocab.json"), "exported vocab dataset")
	_check(FileAccess.file_exists("res://localization/zh-Hant.json"), "exported zh-Hant localization")
	_check(FileAccess.file_exists("res://assets/fonts/NotoSansTC-OFL.txt"), "exported NotoSansTC OFL")
	_check(not ResourceLoader.exists("res://test/test_suite.tscn"), "test scene excluded")
	_check(not ResourceLoader.exists("res://tools/capture_native.gd"), "native capture tool excluded")

	var vocab := VocabStore.new()
	_check(vocab.total_count() == 2000, "exported pack has 2000 vocab entries")

	var font := load("res://assets/template/fonts/ui_regular.tres") as Font
	_check(font != null, "exported font")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://localization/zh-Hant.json"))
	for value: String in catalog.values():
		for index: int in value.length():
			var cp := value.unicode_at(index)
			if cp >= 32:
				_check(font != null and font.has_char(cp), "exported glyph: %d" % cp)

	var packed := load("res://scenes/main.tscn") as PackedScene
	_check(packed != null, "exported main scene")
	if packed != null:
		var main := packed.instantiate()
		root.add_child(main)
		await process_frame
		await process_frame
		_check(bool((main.get("_home_screen") as Control).visible), "pack boots to home")
		_check(not main.has_method("_open_tuning"), "release tuning panel excluded")
		main.call("_start_selected_round")
		await process_frame
		_check(bool((main.get("_quiz_screen") as Control).visible), "pack starts quiz round")
		var audio := root.get_node("AudioDirector")
		_check(not bool(audio.call("play_cue", "ui.confirm")), "pack missing SFX is silent")
		audio.call("release_streams")
		main.queue_free()
		await process_frame

	if _failures.is_empty():
		print("[exported-pack] PASS: identity, 2000 words, resources, fonts, exclusions, boot, quiz")
		quit(0)
	else:
		for failure: String in _failures:
			push_error("[exported-pack] " + failure)
		quit(1)


func _check(condition: bool, context: String) -> void:
	if not condition and context not in _failures:
		_failures.append(context)
