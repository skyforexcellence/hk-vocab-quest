extends Node

signal locale_changed(locale: String)

const DEFAULT_LOCALE := "zh-Hant"
const CATALOG_PATHS := {
	"zh-Hant": "res://localization/zh-Hant.json",
}

var _catalogs: Dictionary = {}
var _locale := DEFAULT_LOCALE


func _ready() -> void:
	for locale: String in CATALOG_PATHS:
		_catalogs[locale] = _load_catalog(str(CATALOG_PATHS[locale]))
	_locale = DEFAULT_LOCALE


static func detect_locale(_os_locale: String) -> String:
	return DEFAULT_LOCALE


static func resolve_locale(_saved: String, _os_locale: String) -> String:
	return DEFAULT_LOCALE


func _load_catalog(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("I18n: missing catalog " + path)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_error("I18n: invalid catalog " + path)
		return {}
	return parsed


func text(key: String, replacements: Dictionary = {}) -> String:
	var active: Dictionary = _catalogs.get(_locale, {})
	var result := str(active.get(key, key))
	for token: Variant in replacements:
		result = result.replace("{%s}" % str(token), str(replacements[token]))
	return result


func t(key: String, replacements: Dictionary = {}) -> String:
	return text(key, replacements)


func get_locale() -> String:
	return _locale


func set_locale(locale: String) -> void:
	if locale != DEFAULT_LOCALE:
		return
	if locale == _locale:
		return
	_locale = DEFAULT_LOCALE
	locale_changed.emit(_locale)


func catalog_keys(locale: String = DEFAULT_LOCALE) -> Array:
	var catalog: Dictionary = _catalogs.get(locale, {})
	return catalog.keys()
