extends Node
## Автозагрузка «Loc»: тонкая обёртка локализации поверх TranslationServer.
## Исходный язык — ru; файлы loc/<locale>.json подключаются без правки кода.

const LOC_DIR := "res://loc"
const SOURCE_LOCALE := "ru"

static var _loaded: bool = false


func _ready() -> void:
	_ensure_loaded()


## Перевод по ключу с подстановкой аргументов %s/%d. При отсутствии перевода возвращает ключ.
func t(key: StringName, args: Array = []) -> String:
	_ensure_loaded()
	var key_text: String = String(key)
	var translated: String = String(TranslationServer.translate(key))
	if translated == key_text or args.is_empty():
		return translated
	return translated % args


func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_load_locale_files()
	TranslationServer.set_locale(SOURCE_LOCALE)


func _load_locale_files() -> void:
	var dir: DirAccess = DirAccess.open(LOC_DIR)
	if dir == null:
		return
	var files: PackedStringArray = dir.get_files()
	files.sort()
	for file_name in files:
		if not file_name.ends_with(".json"):
			continue
		var path: String = "%s/%s" % [LOC_DIR, file_name]
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not (parsed is Dictionary):
			continue
		var translation: Translation = Translation.new()
		translation.locale = file_name.get_basename()
		for key in parsed.keys():
			translation.add_message(StringName(String(key)), StringName(str(parsed[key])))
		TranslationServer.add_translation(translation)
