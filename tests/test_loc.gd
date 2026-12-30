extends "res://tests/test_case.gd"

const LocScript := preload("res://scripts/autoload/loc.gd")
const LOC_DIR := "res://loc"
const RU_PATH := "res://loc/ru.json"
const ALLOWED_PREFIXES: Array[String] = ["ui.", "check.", "dlg.", "item.", "loc."]


func _ru_data() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RU_PATH))
	if parsed is Dictionary:
		return parsed
	return {}


func _collect_files(root: String, extension: String, out: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(root)
	if dir == null:
		return
	var files: PackedStringArray = dir.get_files()
	files.sort()
	for file_name in files:
		if file_name.ends_with(extension):
			out.append("%s/%s" % [root, file_name])
	var subdirs: PackedStringArray = dir.get_directories()
	subdirs.sort()
	for subdir in subdirs:
		_collect_files("%s/%s" % [root, subdir], extension, out)


func _collect_used_keys_in_json(value: Variant, used: Dictionary) -> void:
	if value is Dictionary:
		for key in value.keys():
			var name_text: String = String(key)
			var item: Variant = value[key]
			if name_text.ends_with("_key") and item is String:
				used[String(item)] = true
			else:
				_collect_used_keys_in_json(item, used)
	elif value is Array:
		for item in value:
			_collect_used_keys_in_json(item, used)


func _strip_comments(text: String) -> String:
	var result: PackedStringArray = PackedStringArray()
	for line in text.split("\n"):
		var hash_index: int = line.find("#")
		if hash_index >= 0:
			line = line.substr(0, hash_index)
		result.append(line)
	return "\n".join(result)


func test_only_ru_locale_file_and_valid_content() -> void:
	var dir: DirAccess = DirAccess.open(LOC_DIR)
	expect(dir != null, "папка loc открывается")
	if dir != null:
		var files: PackedStringArray = dir.get_files()
		var has_ru: bool = false
		for file_name in files:
			if file_name.ends_with(".import") or file_name.begins_with("."):
				continue
			if file_name == "ru.json":
				has_ru = true
			expect(file_name.begins_with("ru."), "в срезе только исходный язык ru: %s" % file_name)
		expect(has_ru, "loc/ru.json существует")

	var ru: Dictionary = _ru_data()
	expect(ru.size() > 0, "loc/ru.json — непустой словарь")
	for key in ru.keys():
		var key_text: String = String(key)
		var has_prefix: bool = false
		for prefix in ALLOWED_PREFIXES:
			if key_text.begins_with(prefix):
				has_prefix = true
		expect(has_prefix, "ключ %s имеет допустимый префикс" % key_text)
		expect(ru[key] is String, "значение %s — строка" % key_text)
		if ru[key] is String:
			expect(not String(ru[key]).is_empty(), "значение %s не пустое" % key_text)


func test_loc_translates_formats_and_falls_back_to_key() -> void:
	var loc: Variant = LocScript.new()
	var ru: Dictionary = _ru_data()

	eq(loc.t(&"ui.main.title"), String(ru.get("ui.main.title", "")), "перевод из ru.json")
	eq(loc.t(&"ui.preset.preset_soldier.name"), "Солдат", "StringName-ключ переводится")
	eq(loc.t("ui.preset.preset_admin.name"), "Администратор", "строковый ключ переводится")
	eq(loc.t(&"ui.perk.lucky.name"), "Удачливый", "имя перка")
	eq(loc.t(&"check.outcome.critical_failure"), "Критический провал", "исход проверки")

	eq(TranslationServer.get_locale(), "ru", "TranslationServer переключён на ru")
	eq(String(TranslationServer.translate("ui.skill.firearms")), "Стрельба", "перевод лежит в TranslationServer")
	expect(TranslationServer.get_loaded_locales().has("ru"), "локаль ru загружена в TranslationServer")

	eq(loc.t(&"missing.key"), "missing.key", "нет перевода — возвращается ключ")
	eq(loc.t(&"missing.key", ["x"]), "missing.key", "ключ без перевода не форматируется")
	eq(loc.t(&"check.summary", ["Успех", 15, 12]), "Успех: 15 против 12", "подстановка %s/%d")
	loc.free()


func test_all_keys_used_in_code_and_data_exist_in_ru() -> void:
	var ru: Dictionary = _ru_data()
	var used: Dictionary = {}

	var script_files: Array[String] = []
	_collect_files("res://scripts", ".gd", script_files)
	var regex: RegEx = RegEx.new()
	regex.compile("Loc\\.t\\(\\s*&?\"([^\"]+)\"")
	for path in script_files:
		var code: String = _strip_comments(FileAccess.get_file_as_string(path))
		for match_result in regex.search_all(code):
			used[match_result.get_string(1)] = true
	expect(used.has("ui.main.title"), "ключ стартовой сцены найден в коде")
	expect(used.size() >= 1, "в коде найдены используемые ключи")

	var data_files: Array[String] = []
	_collect_files("res://data", ".json", data_files)
	for path in data_files:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		expect(parsed is Dictionary, "JSON данных читается: %s" % path)
		if parsed is Dictionary:
			_collect_used_keys_in_json(parsed, used)
	expect(used.has("ui.preset.preset_admin.name"), "ключ пресета найден в данных")
	expect(used.has("ui.perk.silver_tongue.description"), "ключ перка найден в данных")
	expect(used.size() >= 18, "собраны ключи из кода и данных (найдено %d)" % used.size())

	var dialog_files: Array[String] = []
	_collect_files("res://dialogs", ".dtl", dialog_files)
	_collect_files("res://dialogs", ".dch", dialog_files)
	expect(dialog_files.size() >= 2, "найдены таймлайн и персонажи Dialogic")
	# В .dch строки экранированы (\"key\"), поэтому обратный слэш перед кавычкой допустим.
	var loc_regex: RegEx = RegEx.new()
	loc_regex.compile("Loc\\.t\\(\\s*&?\\\\?\"([^\"\\\\]+)")
	var choice_regex: RegEx = RegEx.new()
	choice_regex.compile("check_choice\\(\\s*\\\\?\"([^\"\\\\]+)")
	for path in dialog_files:
		var raw: String = FileAccess.get_file_as_string(path)
		for match_result in loc_regex.search_all(raw):
			used[match_result.get_string(1)] = true
		for match_result in choice_regex.search_all(raw):
			used[match_result.get_string(1)] = true
	expect(used.has("dlg.check_demo.choice.mechanics"), "ключ варианта из таймлайна найден")
	expect(used.has("dlg.character.watcher"), "ключ имени персонажа из .dch найден")

	for key in used.keys():
		expect(ru.has(key), "ключ %s из кода/данных/диалогов есть в loc/ru.json" % key)


func test_no_cyrillic_player_texts_outside_loc() -> void:
	var regex: RegEx = RegEx.new()
	regex.compile("\"([^\"]*[А-Яа-яЁё][^\"]*)\"")

	var script_files: Array[String] = []
	_collect_files("res://scripts", ".gd", script_files)
	for path in script_files:
		var code: String = _strip_comments(FileAccess.get_file_as_string(path))
		var found: RegExMatch = regex.search(code)
		expect(found == null, "русская строка в коде %s: %s" % [path, "" if found == null else found.get_string(1)])

	var data_files: Array[String] = []
	_collect_files("res://data", ".json", data_files)
	for path in data_files:
		var raw: String = FileAccess.get_file_as_string(path)
		expect(regex.search(raw) == null, "русский текст в данных %s должен быть заменён ключом" % path)

	var scene_files: Array[String] = []
	_collect_files("res://scenes", ".tscn", scene_files)
	for path in scene_files:
		var raw: String = FileAccess.get_file_as_string(path)
		expect(regex.search(raw) == null, "русский текст в сцене %s должен быть заменён ключом" % path)

	var dialog_files: Array[String] = []
	_collect_files("res://dialogs", ".dtl", dialog_files)
	_collect_files("res://dialogs", ".dch", dialog_files)
	_collect_files("res://dialogs", ".json", dialog_files)
	expect(dialog_files.size() >= 3, "найдены файлы диалогов для проверки")
	for path in dialog_files:
		var raw: String = FileAccess.get_file_as_string(path)
		expect(regex.search(raw) == null, "русский текст в файле диалогов %s должен быть заменён ключом" % path)
