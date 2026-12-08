class_name VocabStore
extends RefCounted

const DATA_PATH := "res://data/vocab.json"

const LEVEL_META := [
	{"id": 1, "code": "lv1", "name": "初中基礎", "subtitle": "中一核心詞彙", "accent": Color("#34D399"), "badge": "res://assets/art/tier_1.png"},
	{"id": 2, "code": "lv2", "name": "初中進階", "subtitle": "中二至中三擴展", "accent": Color("#38BDF8"), "badge": "res://assets/art/tier_2.png"},
	{"id": 3, "code": "lv3", "name": "中學核心", "subtitle": "中三至中四必備", "accent": Color("#60A5FA"), "badge": "res://assets/art/tier_3.png"},
	{"id": 4, "code": "lv4", "name": "高中進階", "subtitle": "中四至中五高階", "accent": Color("#A78BFA"), "badge": "res://assets/art/tier_4.png"},
	{"id": 5, "code": "lv5", "name": "DSE 挑戰", "subtitle": "高分衝星詞彙", "accent": Color("#F5B942"), "badge": "res://assets/art/tier_5.png"},
]

var _words: Array[Dictionary] = []
var _by_id: Dictionary = {}
var _by_level: Dictionary = {}
var _loaded := false
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()
	load_dataset()


func load_dataset(path: String = DATA_PATH) -> bool:
	_words.clear()
	_by_id.clear()
	_by_level.clear()
	for meta: Dictionary in LEVEL_META:
		_by_level[int(meta.id)] = []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("VocabStore: missing dataset " + path)
		_loaded = false
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_error("VocabStore: invalid JSON in " + path)
		_loaded = false
		return false
	var raw_words: Variant = parsed.get("words", [])
	if not raw_words is Array:
		_loaded = false
		return false
	for item: Variant in raw_words:
		if not item is Dictionary:
			continue
		var entry: Dictionary = {
			"id": int(item.get("id", 0)),
			"level": clampi(int(item.get("level", 1)), 1, 5),
			"word": str(item.get("word", "")).strip_edges().to_lower(),
			"pos": str(item.get("pos", "")).strip_edges(),
			"zh": str(item.get("zh", "")).strip_edges(),
			"example": str(item.get("example", "")).strip_edges(),
		}
		if entry.id <= 0 or entry.word.is_empty() or entry.zh.is_empty():
			continue
		_words.append(entry)
		_by_id[entry.id] = entry
		(_by_level[entry.level] as Array).append(entry)
	_loaded = _words.size() > 0
	return _loaded


func is_loaded() -> bool:
	return _loaded


func total_count() -> int:
	return _words.size()


func get_levels() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for meta: Dictionary in LEVEL_META:
		var item := meta.duplicate(true)
		item["count"] = (_by_level.get(int(meta.id), []) as Array).size()
		out.append(item)
	return out


func get_level_meta(level: int) -> Dictionary:
	for meta: Dictionary in LEVEL_META:
		if int(meta.id) == level:
			var item := meta.duplicate(true)
			item["count"] = (_by_level.get(level, []) as Array).size()
			return item
	return LEVEL_META[0].duplicate(true)


func get_words_for_level(level: int) -> Array:
	return (_by_level.get(level, []) as Array)


func get_word_by_id(word_id: int) -> Dictionary:
	return _by_id.get(word_id, {})


func count_mastered_in_level(level: int, mastered_set: Dictionary) -> int:
	var count := 0
	for entry: Dictionary in get_words_for_level(level):
		if mastered_set.has(int(entry.id)):
			count += 1
	return count


func search(query: String, filter_mode: String = "all", mastered_set: Dictionary = {}, wrong_ids: Array[int] = []) -> Array[Dictionary]:
	var q := query.strip_edges().to_lower()
	var wrong_map: Dictionary = {}
	for wid: int in wrong_ids:
		wrong_map[wid] = true

	var pool: Array = _words
	if filter_mode.begins_with("lv"):
		var lv := int(filter_mode.substr(2))
		pool = get_words_for_level(lv)

	var results: Array[Dictionary] = []
	for entry: Dictionary in pool:
		var wid := int(entry.id)
		if filter_mode == "mastered" and not mastered_set.has(wid):
			continue
		if filter_mode == "wrong" and not wrong_map.has(wid):
			continue
		if not q.is_empty():
			var w: String = str(entry.word)
			var zh: String = str(entry.zh).to_lower()
			var pos: String = str(entry.pos).to_lower()
			if not (w.contains(q) or zh.contains(q) or pos.contains(q)):
				continue
		results.append(entry)
	return results


func build_round_questions(
	level: int,
	mode: String,
	count: int,
	mastered_set: Dictionary = {},
	wrong_ids: Array[int] = [],
	review_only: bool = false,
	seed_override: int = 0
) -> Array[Dictionary]:
	if seed_override != 0:
		_rng.seed = seed_override
	else:
		_rng.randomize()

	var candidates: Array[Dictionary] = []
	if review_only:
		for wid: int in wrong_ids:
			var entry := get_word_by_id(wid)
			if not entry.is_empty():
				candidates.append(entry)
		_shuffle(candidates)
	else:
		var unmastered: Array[Dictionary] = []
		var mastered: Array[Dictionary] = []
		for entry: Dictionary in get_words_for_level(level):
			if mastered_set.has(int(entry.id)):
				mastered.append(entry)
			else:
				unmastered.append(entry)
		_shuffle(unmastered)
		_shuffle(mastered)
		# Prioritise unmastered words so students continuously expand their vocabulary.
		candidates.append_array(unmastered)
		candidates.append_array(mastered)

	var target_count := mini(maxi(1, count), candidates.size())
	var questions: Array[Dictionary] = []
	var mixed_cycle := ["meaning", "cloze", "spelling"]

	for index: int in target_count:
		var entry: Dictionary = candidates[index]
		var q_type := mode
		if mode == "mixed":
			q_type = mixed_cycle[index % mixed_cycle.size()]
		questions.append(_make_question(entry, q_type))
	return questions


func _make_question(entry: Dictionary, q_type: String) -> Dictionary:
	var distractors := _pick_distractors(entry, 3)
	var question := {
		"type": q_type,
		"word_id": int(entry.id),
		"level": int(entry.level),
		"word": str(entry.word),
		"pos": str(entry.pos),
		"zh": str(entry.zh),
		"example": str(entry.example),
		"cloze_sentence": make_cloze_sentence(str(entry.example), str(entry.word)),
		"options": [],
		"correct_index": 0,
		"letter_bank": [],
	}

	if q_type == "meaning":
		var opts: Array[Dictionary] = [
			{"label": str(entry.zh), "correct": true, "word_id": int(entry.id)},
		]
		for d: Dictionary in distractors:
			opts.append({"label": str(d.zh), "correct": false, "word_id": int(d.id)})
		_shuffle(opts)
		for idx: int in opts.size():
			if bool(opts[idx].correct):
				question.correct_index = idx
		question.options = opts
	elif q_type == "cloze":
		var opts: Array[Dictionary] = [
			{"label": str(entry.word), "sublabel": str(entry.pos), "correct": true, "word_id": int(entry.id)},
		]
		for d: Dictionary in distractors:
			opts.append({"label": str(d.word), "sublabel": str(d.pos), "correct": false, "word_id": int(d.id)})
		_shuffle(opts)
		for idx: int in opts.size():
			if bool(opts[idx].correct):
				question.correct_index = idx
		question.options = opts
	else:
		question.letter_bank = _make_letter_bank(str(entry.word))

	return question


func _pick_distractors(target: Dictionary, needed: int) -> Array[Dictionary]:
	var level_pool: Array = get_words_for_level(int(target.level))
	var same_pos: Array[Dictionary] = []
	var other_pos: Array[Dictionary] = []
	var target_id := int(target.id)
	var target_zh := str(target.zh)
	var target_word := str(target.word)
	var target_pos := str(target.pos)

	for entry: Dictionary in level_pool:
		if int(entry.id) == target_id:
			continue
		if str(entry.zh) == target_zh or str(entry.word) == target_word:
			continue
		if str(entry.pos) == target_pos:
			same_pos.append(entry)
		else:
			other_pos.append(entry)

	_shuffle(same_pos)
	_shuffle(other_pos)

	var picked: Array[Dictionary] = []
	var used_zh: Dictionary = {target_zh: true}
	for pool: Array[Dictionary] in [same_pos, other_pos]:
		for entry: Dictionary in pool:
			if picked.size() >= needed:
				break
			var zh := str(entry.zh)
			if used_zh.has(zh):
				continue
			used_zh[zh] = true
			picked.append(entry)
		if picked.size() >= needed:
			break
	return picked


func _make_letter_bank(word: String) -> Array[String]:
	var letters: Array[String] = []
	for idx: int in word.length():
		letters.append(word.substr(idx, 1))
	var decoys := "eariotnslcudpmhgbfywkvxz"
	var extra_count := clampi(14 - letters.size(), 2, 4)
	var attempts := 0
	while extra_count > 0 and attempts < 40:
		attempts += 1
		var ch := decoys.substr(_rng.randi_range(0, decoys.length() - 1), 1)
		letters.append(ch)
		extra_count -= 1
	_shuffle_strings(letters)
	return letters


static func make_cloze_sentence(example: String, word: String) -> String:
	var regex := RegEx.new()
	var err := regex.compile("(?i)\\b" + _escape_regex(word) + "\\b")
	if err == OK:
		var replaced := regex.sub(example, "________", false)
		if replaced != example:
			return replaced
	return example.replacen(word, "________")


static func _escape_regex(text: String) -> String:
	var special := "\\.^$*+?()[]{}|"
	var out := ""
	for i: int in text.length():
		var ch := text.substr(i, 1)
		if special.contains(ch):
			out += "\\" + ch
		else:
			out += ch
	return out


func _shuffle(arr: Array) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _shuffle_strings(arr: Array[String]) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: String = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
