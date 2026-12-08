extends SceneTree

# Native renderer evidence only; tools/ is excluded from every playable export.

func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var capture_path := OS.get_environment("VOCAB_CAPTURE_PATH")
	if capture_path.is_empty():
		push_error("VOCAB_CAPTURE_PATH must name an output PNG")
		quit(1)
		return
	var state := OS.get_environment("VOCAB_CAPTURE_STATE")
	var main: Variant = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var saves: Variant = root.get_node("SaveStore")
	saves.call("reset_progress")
	saves.call("record_answer", 1, true)
	saves.call("record_answer", 2, true)
	saves.call("record_answer", 401, true)
	saves.call("record_answer", 801, false)
	saves.call("record_answer", 1201, false)
	main.call("_refresh_home")

	if state == "quiz_meaning":
		main.call("_select_level", 3)
		main.call("_select_mode", "meaning")
		var empty_ids: Array[int] = []
		main.call("_start_quiz", 3, "meaning", false, empty_ids, 101)
		await process_frame
		var session: QuizSession = main.get("_session")
		var q := session.current_question()
		main.call("_on_option_chosen", int(q.correct_index))
	elif state == "quiz_spelling":
		main.call("_select_level", 5)
		main.call("_select_mode", "spelling")
		var empty_ids2: Array[int] = []
		main.call("_start_quiz", 5, "spelling", false, empty_ids2, 202)
		await process_frame
		main.call("_on_spelling_hint")
	elif state == "result":
		var empty_ids3: Array[int] = []
		main.call("_start_quiz", 2, "mixed", false, empty_ids3, 303)
		await process_frame
		var session: QuizSession = main.get("_session")
		var idx := 0
		while not session.finished:
			var q := session.current_question()
			if str(q.type) in ["meaning", "cloze"]:
				var pick := int(q.correct_index) if idx != 2 else (int(q.correct_index) + 1) % 4
				main.call("_on_option_chosen", pick)
			else:
				var word := str(q.word)
				for i: int in word.length():
					main.call("_append_typed_char", word.substr(i, 1))
				main.call("_on_spelling_submit")
			main.call("_on_next_question")
			idx += 1
	elif state == "dictionary":
		main.call("_show_dictionary")

	for _frame: int in 6:
		await process_frame
	await create_timer(0.2).timeout
	var image := root.get_texture().get_image()
	var error := image.save_png(capture_path)
	saves.call("reset_progress")
	print("[capture] %s (%s)" % [capture_path, error_string(error)])
	root.get_node("AudioDirector").call("release_streams")
	await process_frame
	quit(0 if error == OK else 1)
