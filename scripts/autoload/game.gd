extends Node
## Автозагрузка «Game»: единый поток случайности, состояние забега и точка входа
## для проверок навыков/характеристик из диалогов (Dialogic), боя и исследования.
## Правила считают только SkillCheck, CharacterRules и DialogueRules.

const Rules := preload("res://scripts/core/skill_check.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const DialogueCore := preload("res://scripts/core/dialogue_rules.gd")
const PERKS_DIR := "res://data/perks"
const DIALOGS_DIR := "res://dialogs"
const DEFAULT_SEED: int = 20260

signal state_changed
signal reward_granted(scene_id: StringName, reward_id: StringName)

var run_seed: int = DEFAULT_SEED
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var state: Dictionary = DialogueCore.default_state()

var _perk_defs: Dictionary = {}
var _scene_rewards: Dictionary = {}


func _ready() -> void:
	# До выбора seed в меню поток всё равно детерминирован.
	rng.seed = run_seed
	_ensure_perks_loaded()


## Начать забег с воспроизводимым seed и чистым состоянием. Вызывается из слоя композиции/меню.
func start_run(seed_value: int) -> void:
	run_seed = seed_value
	rng.seed = seed_value
	state = DialogueCore.default_state()
	state_changed.emit()


## Записать актора забега (результат создания персонажа/демо): атрибуты, навыки, перки.
func set_actor(actor: Dictionary) -> void:
	var attributes: Variant = actor.get("attributes", {})
	var skills: Variant = actor.get("skills", {})
	var perks: Variant = actor.get("perks", [])
	state["actor"] = {
		"preset": String(actor.get("preset", "")),
		"attributes": attributes.duplicate(true) if attributes is Dictionary else {},
		"skills": skills.duplicate(true) if skills is Dictionary else {},
		"perks": perks.duplicate() if perks is Array else [],
	}
	state_changed.emit()


## Выдать награду сцены по данным res://dialogs/<scene_id>.json.
## Эффекты применяет DialogueRules, состояние меняет только Game.
## Возвращает false, если награды нет или она не изменила состояние.
func apply_reward(scene_id: StringName, reward_id: StringName) -> bool:
	var scene_text: String = String(scene_id)
	if scene_text.is_empty() or not scene_text.is_valid_identifier():
		return false
	var effects: Dictionary = DialogueCore.reward_from_scene_data(
		_scene_reward_data(scene_text),
		reward_id
	)
	if effects.is_empty():
		return false
	var next_state: Dictionary = DialogueCore.apply_effects(state, effects)
	if next_state == state:
		return false
	state = next_state
	state_changed.emit()
	reward_granted.emit(scene_id, reward_id)
	return true


## Установлен ли флаг забега (условия Dialogic: Game.has_flag("...")).
func has_flag(flag: StringName) -> bool:
	var flags: Variant = state.get("flags", {})
	return flags is Dictionary and bool((flags as Dictionary).get(String(flag), false))


## Отношение фракции (условия Dialogic: Game.attitude("pastva")).
func attitude(faction: StringName) -> int:
	var values: Variant = state.get("attitude", {})
	if not (values is Dictionary):
		return 0
	return int((values as Dictionary).get(String(faction), 0))


## Единая проверка навыка или характеристики актора.
## actor: { attributes: {...}, skills: {...}, perks: [...] } (недостающие части пусты).
## primary/secondary — навык или характеристика; secondary необязателен.
## Бросок идёт через Game.rng, профиль перков — через CharacterRules.
func check(
	actor: Dictionary,
	primary: StringName,
	difficulty: int,
	secondary: StringName = &"",
	extra_modifier: int = 0
) -> Dictionary:
	var primary_value: int = CharacterCore.actor_value(actor, primary)
	var secondary_value: int = 0
	if secondary != &"":
		secondary_value = CharacterCore.actor_value(actor, secondary)
	var profile: Dictionary = CharacterCore.build_check_profile(
		actor,
		primary,
		secondary,
		extra_modifier,
		_ensure_perks_loaded()
	)
	var result: Dictionary = Rules.resolve(
		Rules.roll_die(rng),
		primary_value,
		secondary_value,
		difficulty,
		int(profile["modifier"]),
		int(profile["crit_fail_max"])
	)
	result["primary"] = primary
	result["secondary"] = secondary
	return result


## Совместимая обёртка старого API: проверка по словарю навыков без перков.
func check_skill(
	skills: Dictionary,
	primary: StringName,
	difficulty: int,
	secondary: StringName = &"",
	modifier: int = 0
) -> Dictionary:
	return check({"skills": skills}, primary, difficulty, secondary, modifier)


func _scene_reward_data(scene_id: String) -> Variant:
	if _scene_rewards.has(scene_id):
		return _scene_rewards[scene_id]
	var path: String = "%s/%s.json" % [DIALOGS_DIR, scene_id]
	var data: Variant = null
	if not FileAccess.file_exists(path):
		push_warning("Dialog reward data not found: %s" % path)
	else:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			data = parsed
		else:
			push_warning("Invalid dialog reward data: %s" % path)
	_scene_rewards[scene_id] = data
	return data


func _ensure_perks_loaded() -> Dictionary:
	if not _perk_defs.is_empty():
		return _perk_defs
	for perk_id in CharacterCore.PERK_IDS:
		var path: String = "%s/%s.json" % [PERKS_DIR, perk_id]
		if not FileAccess.file_exists(path):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			_perk_defs[perk_id] = parsed
	return _perk_defs
