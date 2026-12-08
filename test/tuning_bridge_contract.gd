extends SceneTree

var observed: Array[Dictionary] = []


func _observe(id: String, requested: Variant, active: Variant) -> void:
	var store := root.get_node("TuningStore")
	observed.append({
		"id": id,
		"requested": requested,
		"active": active,
		"hud": store.get_value("ui.hud.opacity"),
	})


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bridge := root.get_node("TuningBridge")
	var store := root.get_node("TuningStore")
	store.end_run()
	store.reset_defaults()
	store.value_changed.connect(_observe)

	var initial: Dictionary = bridge.describe()
	assert(initial.controls.size() == store.get_settings().size())
	assert(initial.schemaDigest.length() == 64)
	assert(not initial.has("revision"))

	for connection: Dictionary in store.value_changed.get_connections():
		assert(connection.callable.get_object() != bridge, "Gameplay events must not notify the bridge")

	bridge.handle_request({"operation": "connect"})
	var heartbeat: Dictionary = bridge.handle_request({"operation": "heartbeat", "requestId": "heartbeat-test"})
	assert(heartbeat == {"operation": "heartbeat", "requestId": "heartbeat-test", "error": ""})

	var wrong_schema: Dictionary = bridge.handle_request({"operation": "apply", "schemaDigest": "wrong", "patch": {"ui.hud.opacity": 0.8}})
	assert(wrong_schema.error == "invalid")

	var invalid: Dictionary = bridge.handle_request({
		"operation": "apply",
		"schemaDigest": initial.schemaDigest,
		"patch": {"ui.hud.opacity": 0.8, "unknown.parameter": 10},
	})
	assert(invalid.error == "invalid")
	assert(store.get_requested_value("ui.hud.opacity") == initial.requested["ui.hud.opacity"])

	var valid: Dictionary = bridge.handle_request({
		"operation": "apply",
		"schemaDigest": initial.schemaDigest,
		"patch": {"ui.hud.opacity": 0.8},
	})
	assert(valid.error == "")
	assert(is_equal_approx(valid.state.active["ui.hud.opacity"], 0.8))

	store.end_run()
	store.reset_defaults()
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var game_id := game.get_instance_id()
	var applied: Dictionary = bridge.handle_request({
		"operation": "apply",
		"schemaDigest": initial.schemaDigest,
		"patch": {"ui.hud.opacity": 0.72, "gameplay.quiz.round_length": 12.0},
	})
	assert(applied.error == "")
	assert(is_equal_approx(store.get_active_value("gameplay.quiz.round_length"), 10.0), "NEXT_RUN stays deferred")
	game.call("_start_selected_round")
	await process_frame
	assert(game.get_instance_id() == game_id, "Apply does not replace the game instance")
	var session: QuizSession = game.get("_session")
	assert(session.total_questions() == 12, "Next run consumes requested round_length")
	assert(not game.has_method("_open_tuning"))
	game.queue_free()
	await process_frame
	bridge.handle_request({"operation": "disconnect"})
	assert(bridge.handle_request({"operation": "apply", "schemaDigest": initial.schemaDigest, "patch": {}}).error == "unavailable")
	print("Tuning request-response contract passed")
	quit(0)
