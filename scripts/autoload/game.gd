extends Node
## Автозагрузка «Game»: единый поток случайности и точка входа для проверок навыков
## из диалогов (Dialogic) и боя. Правила считает только SkillCheck.

const Rules := preload("res://scripts/core/skill_check.gd")
const DEFAULT_SEED: int = 20260

var run_seed: int = DEFAULT_SEED
var rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	# До выбора seed в меню поток всё равно детерминирован.
	rng.seed = run_seed


## Начать забег с воспроизводимым seed. Вызывается из слоя композиции/меню.
func start_run(seed_value: int) -> void:
	run_seed = seed_value
	rng.seed = seed_value


## Проверка навыка актора. skills — словарь вида {"firearms": 2, ...};
## неизвестный навык считается нулевым. Возвращает результат SkillCheck.resolve.
func check_skill(
	skills: Dictionary,
	primary: StringName,
	difficulty: int,
	secondary: StringName = &"",
	modifier: int = 0
) -> Dictionary:
	var primary_value: int = int(skills.get(primary, 0))
	var secondary_value: int = 0
	if secondary != &"":
		secondary_value = int(skills.get(secondary, 0))
	var result: Dictionary = Rules.resolve(
		Rules.roll_die(rng),
		primary_value,
		secondary_value,
		difficulty,
		modifier
	)
	result["primary"] = primary
	result["secondary"] = secondary
	return result
