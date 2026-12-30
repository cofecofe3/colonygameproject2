extends Node
## Автозагрузка «DialogBridge»: тонкий мост между Dialogic и Game.check.
## Проверки идут только через Game.check; награды — через Game.apply_reward.
## Таймлайн читает last_success/last_outcome, тег варианта даёт check_choice().

const DialogueCore := preload("res://scripts/core/dialogue_rules.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const DIALOGS_DIR := "res://dialogs"

var last_result: Dictionary = {}
var last_success: bool = false
var last_outcome: String = ""
var last_total: int = 0
var last_die: int = 0
var last_difficulty: int = 0


## Проверка актора из Game.state через Game.check.
## Возвращает { success, outcome, total, die, difficulty }; outcome — имя исхода.
func check(
	primary: StringName,
	difficulty: int,
	secondary: StringName = &"",
	extra_modifier: int = 0
) -> Dictionary:
	var actor: Variant = Game.state.get("actor", {})
	var raw: Dictionary = Game.check(
		actor if actor is Dictionary else {},
		primary,
		difficulty,
		secondary,
		extra_modifier
	)
	var payload: Dictionary = DialogueCore.check_result(raw)
	last_result = payload
	last_success = bool(payload["success"])
	last_outcome = String(payload["outcome"])
	last_total = int(payload["total"])
	last_die = int(payload["die"])
	last_difficulty = int(payload["difficulty"])
	return payload


## Тег проверки для варианта: [Показатель значение|сложность].
func check_tag(primary: StringName, difficulty: int) -> String:
	var actor: Variant = Game.state.get("actor", {})
	var value: int = CharacterCore.actor_value(actor if actor is Dictionary else {}, primary)
	var label_key: StringName = DialogueCore.check_label_key(primary)
	var label: String = Loc.t(label_key) if label_key != &"" else Loc.t(&"check.unknown")
	return Loc.t(&"check.tag", [label, value, difficulty])


## Текст варианта с проверкой: ключ локализации + тег [Показатель значение|сложность].
func check_choice(text_key: StringName, primary: StringName, difficulty: int) -> String:
	return Loc.t(text_key, [check_tag(primary, difficulty)])


## Путь к таймлайну сцены; пустая строка, если id некорректен.
func scene_path(scene_id: StringName) -> String:
	var scene_text: String = String(scene_id)
	if not scene_text.is_valid_identifier():
		return ""
	return "%s/%s.dtl" % [DIALOGS_DIR, scene_text]


## Начать таймлайн сцены res://dialogs/<scene_id>.dtl (layout создаёт Dialogic).
## Таймлайн предварительно загружается и разбирается, чтобы не оставить пустой layout.
func start_scene(scene_id: StringName) -> Node:
	reset()
	var path: String = scene_path(scene_id)
	if path.is_empty():
		push_error("Invalid dialog scene id: %s" % String(scene_id))
		return null
	if not ResourceLoader.exists(path):
		push_error("Dialog timeline not found: %s" % path)
		return null
	var dialogic: Node = get_node_or_null("/root/Dialogic")
	if dialogic == null:
		push_error("Dialogic autoload is missing")
		return null
	if not dialogic.timeline_exists(path):
		push_error("Dialog timeline is not a valid Dialogic timeline: %s" % path)
		return null
	var timeline: Variant = dialogic.preload_timeline(path)
	if timeline == null:
		push_error("Dialog timeline failed to load: %s" % path)
		return null
	var layout: Node = dialogic.start(timeline)
	if layout == null:
		push_error("Dialogic layout failed to start: %s" % path)
		return null
	return layout


## Сбросить последний результат проверки (перед новым таймлайном).
func reset() -> void:
	last_result = {}
	last_success = false
	last_outcome = ""
	last_total = 0
	last_die = 0
	last_difficulty = 0
