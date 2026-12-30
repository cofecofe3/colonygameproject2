class_name DialogueRules
extends RefCounted
## Чистые правила диалогов: исходы проверок, теги, награды и состояние сцены.
## Файловый ввод, автозагрузки и RNG здесь запрещены.

const SkillCheckCore := preload("res://scripts/core/skill_check.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")

const OUTCOME_NAMES: Dictionary = {
	SkillCheckCore.Outcome.CRITICAL_FAILURE: "critical_failure",
	SkillCheckCore.Outcome.FAILURE: "failure",
	SkillCheckCore.Outcome.SUCCESS: "success",
	SkillCheckCore.Outcome.CRITICAL_SUCCESS: "critical_success",
}


## Имя исхода проверки для условий Dialogic и ключей check.outcome.*.
static func outcome_name(outcome: int) -> String:
	return String(OUTCOME_NAMES.get(outcome, "failure"))


## Сводка результата Game.check для моста: { success, outcome, total, die, difficulty }.
static func check_result(result: Dictionary) -> Dictionary:
	return {
		"success": bool(result.get("success", false)),
		"outcome": outcome_name(int(result.get("outcome", SkillCheckCore.Outcome.FAILURE))),
		"total": int(result.get("total", 0)),
		"die": int(result.get("die", 0)),
		"difficulty": int(result.get("difficulty", 0)),
	}


## Ключ подписи показателя: навык — полное имя, характеристика — краткое (ИНТ/ЛВК/…).
static func check_label_key(primary: StringName) -> StringName:
	var name_text: String = String(primary)
	if CharacterCore.SKILLS.has(name_text):
		return StringName("ui.skill.%s" % name_text)
	if CharacterCore.ATTRIBUTES.has(name_text):
		return StringName("ui.attribute.%s.short" % name_text)
	return &""


## Начальное состояние забега (только JSON-сериализуемые данные).
static func default_state() -> Dictionary:
	return {
		"actor": {
			"preset": "",
			"attributes": {},
			"skills": {},
			"perks": [],
		},
		"flags": {},
		"items": [],
		"xp": 0,
		"attitude": {},
	}


## Применить эффекты награды к состоянию, вернуть новое состояние (вход не мутируется).
## Поддерживаются поля flag/flags, item/items, xp, attitude (фракция → дельта).
## Некорректные поля игнорируются.
static func apply_effects(state: Dictionary, effects: Dictionary) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var flags: Dictionary = _dict_field(next, "flags")
	var items: Array = _array_field(next, "items")
	var attitude: Dictionary = _dict_field(next, "attitude")

	var flag_value: Variant = effects.get("flag", null)
	if flag_value is String and not (flag_value as String).is_empty():
		flags[flag_value] = true
	var flags_value: Variant = effects.get("flags", null)
	if flags_value is Array:
		for item in flags_value:
			if item is String and not (item as String).is_empty():
				flags[item] = true

	var item_value: Variant = effects.get("item", null)
	if item_value is String and not (item_value as String).is_empty():
		items.append(item_value)
	var items_value: Variant = effects.get("items", null)
	if items_value is Array:
		for item in items_value:
			if item is String and not (item as String).is_empty():
				items.append(item)

	var xp_value: Variant = effects.get("xp", null)
	if xp_value is int or xp_value is float:
		next["xp"] = maxi(0, int(next.get("xp", 0)) + int(xp_value))

	var attitude_value: Variant = effects.get("attitude", null)
	if attitude_value is Dictionary:
		for faction in (attitude_value as Dictionary).keys():
			var delta: Variant = (attitude_value as Dictionary)[faction]
			if not (faction is String) or not (delta is int or delta is float):
				continue
			if String(faction).is_empty():
				continue
			attitude[faction] = int(attitude.get(faction, 0)) + int(delta)

	return next


## Эффекты награды reward_id из данных сцены { "rewards": { id: { ... } } }.
## Возвращает пустой словарь, если данные или награда некорректны.
static func reward_from_scene_data(data: Variant, reward_id: StringName) -> Dictionary:
	if not (data is Dictionary):
		return {}
	var rewards: Variant = (data as Dictionary).get("rewards", null)
	if not (rewards is Dictionary):
		return {}
	var key: String = String(reward_id)
	var reward: Variant = (rewards as Dictionary).get(key, null)
	if not (reward is Dictionary):
		return {}
	return (reward as Dictionary).duplicate(true)


static func _dict_field(state: Dictionary, field: String) -> Dictionary:
	var value: Variant = state.get(field, null)
	if value is Dictionary:
		return value
	var fresh: Dictionary = {}
	state[field] = fresh
	return fresh


static func _array_field(state: Dictionary, field: String) -> Array:
	var value: Variant = state.get(field, null)
	if value is Array:
		return value
	var fresh: Array = []
	state[field] = fresh
	return fresh
