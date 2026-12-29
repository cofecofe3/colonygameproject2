extends Node
## Автозагрузка «Game»: единый поток случайности и точка входа для проверок
## навыков/характеристик из диалогов (Dialogic), боя и исследования.
## Правила считают только SkillCheck и CharacterRules.

const Rules := preload("res://scripts/core/skill_check.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const PERKS_DIR := "res://data/perks"
const DEFAULT_SEED: int = 20260

var run_seed: int = DEFAULT_SEED
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _perk_defs: Dictionary = {}


func _ready() -> void:
	# До выбора seed в меню поток всё равно детерминирован.
	rng.seed = run_seed
	_ensure_perks_loaded()


## Начать забег с воспроизводимым seed. Вызывается из слоя композиции/меню.
func start_run(seed_value: int) -> void:
	run_seed = seed_value
	rng.seed = seed_value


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
