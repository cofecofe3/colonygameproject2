class_name CharacterRules
extends RefCounted
## Чистые правила персонажа: характеристики, навыки, пресеты, перки и проверки.
## Данные пресетов/перков передаются снаружи (JSON), файлового ввода здесь нет.

const SkillCheckCore := preload("res://scripts/core/skill_check.gd")

const ATTRIBUTES: Array[String] = ["intellect", "agility", "strength", "charisma", "luck"]
const SKILLS: Array[String] = [
	"firearms",
	"melee",
	"throwing",
	"explosives",
	"mechanics",
	"stealth",
	"persuasion",
	"perception",
]
const PRESET_IDS: Array[String] = ["preset_admin", "preset_mechanic", "preset_soldier"]
const PERK_IDS: Array[String] = [
	"lucky",
	"unlucky",
	"strong",
	"weak",
	"tough",
	"observant",
	"silver_tongue",
]
const EXCLUSIVE_PAIRS: Array = [["lucky", "unlucky"], ["strong", "weak"]]

const ATTRIBUTE_BASE: int = 2
const ATTRIBUTE_POOL: int = 8
const ATTRIBUTE_MIN: int = 1
const ATTRIBUTE_MAX: int = 6
const ATTRIBUTE_TOTAL: int = 18


## Стартовое распределение: 2 во всех характеристиках, 8 очков в запасе.
static func starting_attributes() -> Dictionary:
	var attributes: Dictionary = {}
	for attribute in ATTRIBUTES:
		attributes[attribute] = ATTRIBUTE_BASE
	return attributes


## Проверка распределения характеристик: все 5 на месте, 1–6, сумма 18.
static func validate_attributes(attributes: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var total: int = 0
	for attribute in ATTRIBUTES:
		if not attributes.has(attribute):
			errors.append("attribute_missing:%s" % attribute)
			continue
		var value: Variant = attributes[attribute]
		if typeof(value) != TYPE_INT:
			errors.append("attribute_type:%s" % attribute)
			continue
		var number: int = int(value)
		if number < ATTRIBUTE_MIN or number > ATTRIBUTE_MAX:
			errors.append("attribute_range:%s" % attribute)
		total += number
	if total != ATTRIBUTE_TOTAL:
		errors.append("attribute_total:%d" % total)
	var unknown: Array[String] = []
	for key in attributes.keys():
		var name_text: String = String(key)
		if not ATTRIBUTES.has(name_text):
			unknown.append(name_text)
	unknown.sort()
	for name_text in unknown:
		errors.append("attribute_unknown:%s" % name_text)
	return errors


## Проверка сборки: пресет, пул перков (цены из данных, ≤1 негативного перка,
## взаимоисключения). Неиспользованные очки допустимы и сгорают.
static func validate_build(build: Dictionary, presets: Dictionary, perks: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var preset_id: String = String(build.get("preset", ""))
	if preset_id == "" or not presets.has(preset_id) or not (presets[preset_id] is Dictionary):
		errors.append("preset_unknown:%s" % preset_id)
		return errors
	var perks_value: Variant = build.get("perks", null)
	if not (perks_value is Array):
		errors.append("perks_missing")
		return errors

	var preset: Dictionary = presets[preset_id]
	var budget: int = int(preset.get("perk_points", 0))
	var seen: Dictionary = {}
	var spent: int = 0
	var negative_count: int = 0
	for perk_id_value in perks_value:
		var perk_id: String = String(perk_id_value)
		if seen.has(perk_id):
			errors.append("perk_duplicate:%s" % perk_id)
			continue
		seen[perk_id] = true
		if not perks.has(perk_id) or not (perks[perk_id] is Dictionary):
			errors.append("perk_unknown:%s" % perk_id)
			continue
		var def: Dictionary = perks[perk_id]
		var cost: int = int(def.get("cost", 0))
		spent += cost
		if bool(def.get("negative", cost < 0)):
			negative_count += 1
	if negative_count > 1:
		errors.append("perk_negative_limit")
	for pair in EXCLUSIVE_PAIRS:
		var first: String = String(pair[0])
		var second: String = String(pair[1])
		if seen.has(first) and seen.has(second):
			errors.append("perk_exclusive:%s/%s" % [first, second])
	if spent > budget:
		errors.append("perk_points_exceeded:%d/%d" % [spent, budget])
	return errors


## Сколько очков характеристик осталось распределить (пул 8, сумма 18).
static func attribute_points_left(attributes: Dictionary) -> int:
	var total: int = 0
	for attribute in ATTRIBUTES:
		var value: Variant = attributes.get(attribute, null)
		if typeof(value) == TYPE_INT:
			total += int(value)
	return ATTRIBUTE_TOTAL - total


## Можно ли изменить характеристику на delta (+1/-1): диапазон 1–6 и лимит пула.
static func can_adjust_attribute(attributes: Dictionary, attribute: String, delta: int) -> bool:
	if delta != 1 and delta != -1:
		return false
	if not ATTRIBUTES.has(attribute) or not attributes.has(attribute):
		return false
	var value: Variant = attributes[attribute]
	if typeof(value) != TYPE_INT:
		return false
	var next_value: int = int(value) + delta
	if next_value < ATTRIBUTE_MIN or next_value > ATTRIBUTE_MAX:
		return false
	if delta > 0 and attribute_points_left(attributes) <= 0:
		return false
	return true


## Новое распределение характеристик; при недопустимом шаге возвращает копию без изменений.
static func adjust_attribute(attributes: Dictionary, attribute: String, delta: int) -> Dictionary:
	var next: Dictionary = attributes.duplicate(true)
	if not can_adjust_attribute(attributes, attribute, delta):
		return next
	next[attribute] = int(attributes[attribute]) + delta
	return next


## Сводка очков перков для UI: бюджет пресета, потрачено (цена из данных), остаток, негативные.
static func perk_points_summary(build: Dictionary, presets: Dictionary, perks: Dictionary) -> Dictionary:
	var preset_id: String = String(build.get("preset", ""))
	var budget: int = 0
	var preset: Variant = presets.get(preset_id, null)
	if preset is Dictionary:
		budget = int((preset as Dictionary).get("perk_points", 0))
	var spent: int = 0
	var negatives: int = 0
	var perk_list: Variant = build.get("perks", [])
	if perk_list is Array:
		var seen: Dictionary = {}
		for perk_id_value in perk_list:
			var perk_id: String = String(perk_id_value)
			if seen.has(perk_id) or not perks.has(perk_id) or not (perks[perk_id] is Dictionary):
				continue
			seen[perk_id] = true
			var def: Dictionary = perks[perk_id]
			var cost: int = int(def.get("cost", 0))
			spent += cost
			if bool(def.get("negative", cost < 0)):
				negatives += 1
	return {"budget": budget, "spent": spent, "left": budget - spent, "negatives": negatives}


## Переключить перк в сборке. Невалидный результат (перебор, второй негативный,
## несовместимость) отклоняется — возвращается исходная сборка.
static func toggle_perk(build: Dictionary, perk_id: String, presets: Dictionary, perks: Dictionary) -> Dictionary:
	var selected: Array = []
	var current: Variant = build.get("perks", [])
	if current is Array:
		selected = (current as Array).duplicate()
	if selected.has(perk_id):
		selected.erase(perk_id)
	else:
		if not perks.has(perk_id):
			return build.duplicate(true)
		selected.append(perk_id)
	var next: Dictionary = build.duplicate(true)
	next["perks"] = selected
	if validate_build(next, presets, perks).is_empty():
		return next
	return build.duplicate(true)


## Навыки пресета из данных (целые значения, только известные навыки).
static func preset_skills(preset_id: String, presets: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var preset: Variant = presets.get(preset_id, null)
	if not (preset is Dictionary):
		return result
	var skills: Variant = (preset as Dictionary).get("skills", {})
	if not (skills is Dictionary):
		return result
	for skill in SKILLS:
		if (skills as Dictionary).has(skill):
			result[skill] = int((skills as Dictionary)[skill])
	return result


## Актор для Game.set_actor: пресет, характеристики, навыки из presets.json, перки.
static func make_actor(
	preset_id: String,
	attributes: Dictionary,
	perk_list: Array,
	presets: Dictionary
) -> Dictionary:
	return {
		"preset": preset_id,
		"attributes": attributes.duplicate(true),
		"skills": preset_skills(preset_id, presets),
		"perks": perk_list.duplicate(),
	}


## Строгая проверка актора перед Game.set_actor: характеристики, пресет/перки, навыки пресета.
static func validate_actor(actor: Dictionary, presets: Dictionary, perks: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var attributes: Variant = actor.get("attributes", null)
	if attributes is Dictionary:
		errors.append_array(validate_attributes(attributes))
	else:
		errors.append("attributes_missing")
	var preset_id: String = String(actor.get("preset", ""))
	errors.append_array(validate_build({"preset": preset_id, "perks": actor.get("perks", null)}, presets, perks))
	var skills: Variant = actor.get("skills", null)
	if not (skills is Dictionary):
		errors.append("skills_missing")
	elif presets.has(preset_id) and presets[preset_id] is Dictionary:
		if skills != preset_skills(preset_id, presets):
			errors.append("skills_mismatch")
	return errors


## Значение показателя актора: сначала навыки, затем характеристики; неизвестный — 0.
static func actor_value(actor: Dictionary, key: StringName) -> int:
	if key == &"":
		return 0
	var name_text: String = String(key)
	var skills: Variant = actor.get("skills", {})
	if skills is Dictionary and skills.has(name_text):
		return int(skills[name_text])
	var attributes: Variant = actor.get("attributes", {})
	if attributes is Dictionary and attributes.has(name_text):
		return int(attributes[name_text])
	return 0


## Значение показателя с учётом перков, меняющих сам показатель (strong/weak и т.п.),
## без бросковых модификаторов (lucky/unlucky).
static func effective_attribute(actor: Dictionary, key: StringName, perk_defs: Dictionary = {}) -> int:
	var value: int = actor_value(actor, key)
	if key == &"":
		return value
	var name_text: String = String(key)
	for def in _perk_defs_for(actor, perk_defs):
		var effects: Dictionary = def.get("effects", {})
		var check_modifiers: Variant = effects.get("check_modifiers", {})
		if check_modifiers is Dictionary:
			value += int((check_modifiers as Dictionary).get(name_text, 0))
	return value


## Профиль проверки от перков актора: модификатор к броску и crit_fail_max.
## Бонусы к конкретным показателям (observant/silver_tongue/strong/weak) применяются
## один раз, если показатель указан основным или вторичным.
static func build_check_profile(
	actor: Dictionary,
	primary: StringName,
	secondary: StringName = &"",
	extra_modifier: int = 0,
	perk_defs: Dictionary = {}
) -> Dictionary:
	var modifier: int = extra_modifier
	var crit_fail_max: int = SkillCheckCore.CRIT_FAIL_DIE
	var relevant: Array[String] = []
	if primary != &"":
		relevant.append(String(primary))
	if secondary != &"" and String(secondary) != String(primary):
		relevant.append(String(secondary))
	for def in _perk_defs_for(actor, perk_defs):
		var effects: Dictionary = def.get("effects", {})
		modifier += int(effects.get("roll_modifier", 0))
		if effects.has("crit_fail_max"):
			crit_fail_max = int(effects["crit_fail_max"])
		var check_modifiers: Variant = effects.get("check_modifiers", {})
		if check_modifiers is Dictionary:
			for key in relevant:
				if check_modifiers.has(key):
					modifier += int(check_modifiers[key])
	return {"modifier": modifier, "crit_fail_max": crit_fail_max}


## Максимум HP с учётом перков (tough: +3).
static func max_hp(base_hp: int, actor: Dictionary, perk_defs: Dictionary = {}) -> int:
	var total: int = base_hp
	for def in _perk_defs_for(actor, perk_defs):
		var effects: Dictionary = def.get("effects", {})
		total += int(effects.get("max_hp", 0))
	return maxi(1, total)


## Урон ближнего боя с учётом перков (strong +1, weak −1, не ниже 1).
static func melee_damage(base_damage: int, actor: Dictionary, perk_defs: Dictionary = {}) -> int:
	var total: int = base_damage
	for def in _perk_defs_for(actor, perk_defs):
		var effects: Dictionary = def.get("effects", {})
		total += int(effects.get("melee_damage", 0))
	return maxi(1, total)


static func _perk_defs_for(actor: Dictionary, perk_defs: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var perks_value: Variant = actor.get("perks", [])
	if not (perks_value is Array):
		return result
	for perk_id in perks_value:
		var def: Variant = perk_defs.get(String(perk_id))
		if def is Dictionary:
			result.append(def)
	return result
