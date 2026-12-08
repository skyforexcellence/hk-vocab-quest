class_name QuizSession
extends RefCounted

var level := 1
var mode := "mixed"
var review_only := false
var questions: Array[Dictionary] = []
var current_index := 0
var score := 0
var combo := 0
var max_combo := 0
var correct_count := 0
var wrong_count := 0
var newly_mastered_count := 0
var elapsed_seconds := 0.0
var answered_current := false
var last_answer_correct := false
var last_points_awarded := 0
var last_selected_index := -1
var last_typed_answer := ""
var last_cleared_wrong := false
var hint_letters_revealed := 0
var finished := false
var history: Array[Dictionary] = []
var wrong_word_ids_in_round: Array[int] = []

var _base_points := 100
var _combo_bonus := 25
var _hint_penalty := 30


func start(
	p_level: int,
	p_mode: String,
	p_questions: Array[Dictionary],
	p_review_only: bool,
	base_points: int = 100,
	combo_bonus: int = 25,
	hint_penalty: int = 30
) -> void:
	level = p_level
	mode = p_mode
	review_only = p_review_only
	questions = p_questions
	current_index = 0
	score = 0
	combo = 0
	max_combo = 0
	correct_count = 0
	wrong_count = 0
	newly_mastered_count = 0
	elapsed_seconds = 0.0
	answered_current = false
	last_answer_correct = false
	last_points_awarded = 0
	last_selected_index = -1
	last_typed_answer = ""
	last_cleared_wrong = false
	hint_letters_revealed = 0
	finished = questions.is_empty()
	history.clear()
	wrong_word_ids_in_round.clear()
	_base_points = base_points
	_combo_bonus = combo_bonus
	_hint_penalty = hint_penalty


func set_hint_penalty(penalty: int) -> void:
	_hint_penalty = maxi(0, penalty)


func current_question() -> Dictionary:
	if current_index < 0 or current_index >= questions.size():
		return {}
	return questions[current_index]


func total_questions() -> int:
	return questions.size()


func is_last_question() -> bool:
	return current_index >= questions.size() - 1


func use_spelling_hint() -> String:
	var q := current_question()
	if q.is_empty() or answered_current:
		return ""
	var word: String = str(q.word)
	var max_reveal := maxi(1, word.length() - 1)
	if hint_letters_revealed < max_reveal:
		hint_letters_revealed += 1
	return word.left(hint_letters_revealed)


func submit_choice(option_index: int) -> Dictionary:
	var q := current_question()
	if q.is_empty() or answered_current:
		return {}
	var is_correct := option_index == int(q.correct_index)
	last_selected_index = option_index
	last_typed_answer = ""
	return _finalize_answer(q, is_correct)


func submit_spelling(typed: String) -> Dictionary:
	var q := current_question()
	if q.is_empty() or answered_current:
		return {}
	var cleaned := typed.strip_edges().to_lower()
	var is_correct := cleaned == str(q.word).to_lower()
	last_selected_index = -1
	last_typed_answer = cleaned
	return _finalize_answer(q, is_correct)


func _finalize_answer(q: Dictionary, is_correct: bool) -> Dictionary:
	answered_current = true
	last_answer_correct = is_correct
	var points := 0
	if is_correct:
		combo += 1
		max_combo = maxi(max_combo, combo)
		correct_count += 1
		var penalty := hint_letters_revealed * _hint_penalty
		points = maxi(20, _base_points + (combo - 1) * _combo_bonus - penalty)
		score += points
	else:
		combo = 0
		wrong_count += 1
		var wid := int(q.word_id)
		if wid not in wrong_word_ids_in_round:
			wrong_word_ids_in_round.append(wid)
	last_points_awarded = points
	history.append({
		"word_id": int(q.word_id),
		"level": int(q.level),
		"word": str(q.word),
		"pos": str(q.pos),
		"zh": str(q.zh),
		"example": str(q.example),
		"type": str(q.type),
		"correct": is_correct,
		"points": points,
	})
	return {
		"word_id": int(q.word_id),
		"correct": is_correct,
		"points": points,
		"combo": combo,
		"score": score,
	}


func advance() -> bool:
	if not answered_current:
		return false
	if is_last_question():
		finished = true
		return false
	current_index += 1
	answered_current = false
	last_answer_correct = false
	last_points_awarded = 0
	last_selected_index = -1
	last_typed_answer = ""
	last_cleared_wrong = false
	hint_letters_revealed = 0
	return true


func accuracy_percent() -> int:
	if history.is_empty():
		return 0
	return int(round(float(correct_count) * 100.0 / float(history.size())))


func get_summary() -> Dictionary:
	return {
		"level": level,
		"mode": mode,
		"review_only": review_only,
		"score": score,
		"correct": correct_count,
		"wrong": wrong_count,
		"total": history.size(),
		"accuracy": accuracy_percent(),
		"max_combo": max_combo,
		"newly_mastered": newly_mastered_count,
		"duration": elapsed_seconds,
		"wrong_ids": wrong_word_ids_in_round.duplicate(),
	}
