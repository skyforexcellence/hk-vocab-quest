extends Node

signal progress_changed

const SAVE_PATH := "user://vocab_quest_save.json"
const TEMP_PATH := "user://vocab_quest_save.tmp"
const SAVE_VERSION := 1
const MAX_RECENT_ROUNDS := 12
const VALID_MODES := ["mixed", "meaning", "cloze", "spelling"]

var _data: Dictionary = {}
var _mastered_set: Dictionary = {}
var _wrong_set: Dictionary = {}


func _ready() -> void:
	_load()


func _default_data() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"selected_level": 1,
		"selected_mode": "mixed",
		"total_score": 0,
		"best_round_score": 0,
		"rounds_completed": 0,
		"mastered_ids": [],
		"wrong_ids": [],
		"recent_rounds": [],
	}


func _load() -> void:
	_data = _default_data()
	_rebuild_sets()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return
	var candidate: Dictionary = parsed
	if int(candidate.get("version", 0)) != SAVE_VERSION:
		return
	_data.selected_level = clampi(int(candidate.get("selected_level", 1)), 1, 5)
	var mode := str(candidate.get("selected_mode", "mixed"))
	_data.selected_mode = mode if mode in VALID_MODES else "mixed"
	_data.total_score = maxi(0, int(candidate.get("total_score", 0)))
	_data.best_round_score = maxi(0, int(candidate.get("best_round_score", 0)))
	_data.rounds_completed = maxi(0, int(candidate.get("rounds_completed", 0)))
	_data.mastered_ids = _sanitize_id_array(candidate.get("mastered_ids", []))
	_data.wrong_ids = _sanitize_id_array(candidate.get("wrong_ids", []))
	var clean_rounds: Array = []
	var raw_rounds: Variant = candidate.get("recent_rounds", [])
	if raw_rounds is Array:
		for item: Variant in raw_rounds:
			if item is Dictionary:
				clean_rounds.append({
					"level": clampi(int(item.get("level", 1)), 0, 5),
					"mode": str(item.get("mode", "mixed")),
					"score": maxi(0, int(item.get("score", 0))),
					"correct": maxi(0, int(item.get("correct", 0))),
					"total": maxi(1, int(item.get("total", 1))),
					"max_combo": maxi(0, int(item.get("max_combo", 0))),
					"duration": clampf(float(item.get("duration", 0.0)), 0.0, 99999.0),
					"review_only": bool(item.get("review_only", false)),
					"created_at": maxi(0, int(item.get("created_at", 0))),
				})
	if clean_rounds.size() > MAX_RECENT_ROUNDS:
		clean_rounds.resize(MAX_RECENT_ROUNDS)
	_data.recent_rounds = clean_rounds
	_rebuild_sets()


func _rebuild_sets() -> void:
	_mastered_set.clear()
	for id: Variant in _data.get("mastered_ids", []):
		_mastered_set[int(id)] = true
	_wrong_set.clear()
	for id: Variant in _data.get("wrong_ids", []):
		_wrong_set[int(id)] = true


func _sanitize_id_array(raw: Variant) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	if raw is Array:
		for v: Variant in raw:
			if v is int or v is float:
				var id := int(v)
				if id >= 1 and id <= 10000 and not seen.has(id):
					seen[id] = true
					result.append(id)
	return result


func save() -> bool:
	var file := FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_data, "  "))
	file.close()
	var temporary := ProjectSettings.globalize_path(TEMP_PATH)
	var destination := ProjectSettings.globalize_path(SAVE_PATH)
	if FileAccess.file_exists(SAVE_PATH):
		var remove_error := DirAccess.remove_absolute(destination)
		if remove_error != OK:
			return false
	return DirAccess.rename_absolute(temporary, destination) == OK


func get_selected_level() -> int:
	return clampi(int(_data.get("selected_level", 1)), 1, 5)


func set_selected_level(level: int) -> void:
	_data.selected_level = clampi(level, 1, 5)
	save()


func get_selected_mode() -> String:
	var mode := str(_data.get("selected_mode", "mixed"))
	return mode if mode in VALID_MODES else "mixed"


func set_selected_mode(mode: String) -> void:
	if mode not in VALID_MODES:
		return
	_data.selected_mode = mode
	save()


func get_total_score() -> int:
	return int(_data.get("total_score", 0))


func get_best_round_score() -> int:
	return int(_data.get("best_round_score", 0))


func get_rounds_completed() -> int:
	return int(_data.get("rounds_completed", 0))


func is_mastered(word_id: int) -> bool:
	return _mastered_set.has(word_id)


func is_wrong(word_id: int) -> bool:
	return _wrong_set.has(word_id)


func get_mastered_count() -> int:
	return _mastered_set.size()


func get_mastered_set() -> Dictionary:
	return _mastered_set.duplicate()


func get_wrong_ids() -> Array[int]:
	var out: Array[int] = []
	for id: Variant in _data.get("wrong_ids", []):
		out.append(int(id))
	return out


func get_wrong_count() -> int:
	return _wrong_set.size()


func record_answer(word_id: int, is_correct: bool) -> Dictionary:
	var newly_mastered := false
	var cleared_wrong := false
	if is_correct:
		if not _mastered_set.has(word_id):
			_mastered_set[word_id] = true
			(_data.mastered_ids as Array).append(word_id)
			newly_mastered = true
		if _wrong_set.has(word_id):
			_wrong_set.erase(word_id)
			(_data.wrong_ids as Array).erase(word_id)
			cleared_wrong = true
	else:
		if not _wrong_set.has(word_id):
			_wrong_set[word_id] = true
			(_data.wrong_ids as Array).append(word_id)
	save()
	progress_changed.emit()
	return {"newly_mastered": newly_mastered, "cleared_wrong": cleared_wrong}


func mark_mastered(word_id: int) -> void:
	record_answer(word_id, true)


func record_round_summary(summary: Dictionary) -> void:
	var round_score := maxi(0, int(summary.get("score", 0)))
	_data.total_score = int(_data.get("total_score", 0)) + round_score
	_data.best_round_score = maxi(int(_data.get("best_round_score", 0)), round_score)
	_data.rounds_completed = int(_data.get("rounds_completed", 0)) + 1
	var rounds: Array = _data.get("recent_rounds", [])
	rounds.push_front({
		"level": clampi(int(summary.get("level", 1)), 0, 5),
		"mode": str(summary.get("mode", "mixed")),
		"score": round_score,
		"correct": maxi(0, int(summary.get("correct", 0))),
		"total": maxi(1, int(summary.get("total", 1))),
		"max_combo": maxi(0, int(summary.get("max_combo", 0))),
		"duration": clampf(float(summary.get("duration", 0.0)), 0.0, 99999.0),
		"review_only": bool(summary.get("review_only", false)),
		"created_at": int(Time.get_unix_time_from_system()),
	})
	if rounds.size() > MAX_RECENT_ROUNDS:
		rounds.resize(MAX_RECENT_ROUNDS)
	_data.recent_rounds = rounds
	save()
	progress_changed.emit()


func get_recent_rounds() -> Array:
	return (_data.get("recent_rounds", []) as Array).duplicate(true)


func reset_progress() -> void:
	_data = _default_data()
	_rebuild_sets()
	save()
	progress_changed.emit()
