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


## Распределение исходов по всем 20 граням d20 (для прогноза UI без RNG).
## Считает те же исходы, что и resolve(), поэтому шансы всегда совпадают с проверкой.
static func outcome_counts(
	primary_value: int,
	secondary_value: int = 0,
	difficulty: int = 10,
	modifier: int = 0,
	crit_fail_max: int = CRIT_FAIL_DIE
) -> Dictionary:
	var counts: Array[int] = [0, 0, 0, 0]
	for die in range(1, DIE_SIDES + 1):
		var result: Dictionary = resolve(
			die, primary_value, secondary_value, difficulty, modifier, crit_fail_max
		)
		counts[int(result["outcome"])] += 1
	var success_count: int = counts[Outcome.SUCCESS] + counts[Outcome.CRITICAL_SUCCESS]
	return {
		"critical_failure": counts[Outcome.CRITICAL_FAILURE],
		"failure": counts[Outcome.FAILURE],
		"success": counts[Outcome.SUCCESS],
		"critical_success": counts[Outcome.CRITICAL_SUCCESS],
		"failure_count": counts[Outcome.FAILURE],
		"success_count": success_count,
		"critical_success_count": counts[Outcome.CRITICAL_SUCCESS],
		"critical_failure_count": counts[Outcome.CRITICAL_FAILURE],
		"failure_percent": roundi(100.0 * counts[Outcome.FAILURE] / DIE_SIDES),
		"success_percent": roundi(100.0 * success_count / DIE_SIDES),
		"critical_success_percent": roundi(100.0 * counts[Outcome.CRITICAL_SUCCESS] / DIE_SIDES),
		"critical_failure_percent": roundi(100.0 * counts[Outcome.CRITICAL_FAILURE] / DIE_SIDES),
	}


## Чистое разрешение проверки по уже выпавшему значению d20.
## Натуральная 20 — всегда крит. успех. Крит. провал срабатывает при die <= crit_fail_max:
## 1 — обычный порог, 0 — отключён («Удачливый»), 2 — «Неудачник».
static func resolve(
	die: int,
	primary_value: int,
	secondary_value: int = 0,
	difficulty: int = 10,
	modifier: int = 0,
	crit_fail_max: int = CRIT_FAIL_DIE
) -> Dictionary:
	var clamped_die: int = clampi(die, 1, DIE_SIDES)
	var fail_max: int = clampi(crit_fail_max, 0, DIE_SIDES - 1)
	var total: int = clamped_die + combined_value(primary_value, secondary_value) + modifier
	var outcome: Outcome = Outcome.FAILURE
	if clamped_die <= fail_max:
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
