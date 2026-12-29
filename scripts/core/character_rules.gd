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
