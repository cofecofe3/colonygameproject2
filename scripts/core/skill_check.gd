class_name SkillCheck
extends RefCounted
## Единая проверка навыков для диалогов и боя.
## Формула: d20 + основной навык + floor(вторичный / 2) + модификатор против сложности.

enum Outcome {
	CRITICAL_FAILURE,
	FAILURE,
	SUCCESS,
	CRITICAL_SUCCESS,
}

const DIE_SIDES: int = 20
const CRIT_FAIL_DIE: int = 1
const CRIT_SUCCESS_DIE: int = 20


## Бросок d20 из переданного генератора; сам генератор состояния не хранит.
static func roll_die(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(1, DIE_SIDES)


## Вклад основного и вторичного навыка в итог проверки.
static func combined_value(primary_value: int, secondary_value: int = 0) -> int:
	return primary_value + floori(secondary_value / 2.0)


## Чистое разрешение проверки по уже выпавшему значению d20.
## Натуральные 1 и 20 — всегда крит. провал и крит. успех, независимо от сложности.
static func resolve(
	die: int,
	primary_value: int,
	secondary_value: int = 0,
	difficulty: int = 10,
	modifier: int = 0
) -> Dictionary:
	var clamped_die: int = clampi(die, 1, DIE_SIDES)
	var total: int = clamped_die + combined_value(primary_value, secondary_value) + modifier
	var outcome: Outcome = Outcome.FAILURE
	if clamped_die == CRIT_FAIL_DIE:
		outcome = Outcome.CRITICAL_FAILURE
	elif clamped_die == CRIT_SUCCESS_DIE:
		outcome = Outcome.CRITICAL_SUCCESS
	elif total >= difficulty:
		outcome = Outcome.SUCCESS
	return {
		"die": clamped_die,
		"total": total,
		"difficulty": difficulty,
		"outcome": outcome,
		"success": outcome == Outcome.SUCCESS or outcome == Outcome.CRITICAL_SUCCESS,
		"critical": outcome == Outcome.CRITICAL_FAILURE or outcome == Outcome.CRITICAL_SUCCESS,
	}
