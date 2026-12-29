extends "res://tests/test_case.gd"

const Rules := preload("res://scripts/core/skill_check.gd")


func test_threshold_success_and_failure() -> void:
	var ok: Dictionary = Rules.resolve(10, 3, 0, 13)
	eq(ok["total"], 13, "10 + 3 = 13")
	eq(ok["outcome"], Rules.Outcome.SUCCESS, "равенство сложности — успех")
	eq(ok["success"], true, "success=true")
	eq(ok["critical"], false, "обычный успех не критический")

	var bad: Dictionary = Rules.resolve(9, 3, 0, 13)
	eq(bad["total"], 12, "9 + 3 = 12")
	eq(bad["outcome"], Rules.Outcome.FAILURE, "ниже сложности — провал")
	eq(bad["success"], false, "success=false")


func test_natural_one_is_critical_failure_even_with_high_total() -> void:
	# 1 + 10 + floor(10/2) + 5 = 21 при сложности 5 — всё равно крит. провал.
	var result: Dictionary = Rules.resolve(1, 10, 10, 5, 5)
	eq(result["total"], 21, "итог всё равно считается")
	eq(result["outcome"], Rules.Outcome.CRITICAL_FAILURE, "натуральная 1 — крит. провал")
	eq(result["success"], false, "крит. провал не успех")
	eq(result["critical"], true, "critical=true")


func test_natural_twenty_is_critical_success_even_against_impossible_dc() -> void:
	var result: Dictionary = Rules.resolve(20, 0, 0, 99)
	eq(result["total"], 20, "итог 20")
	eq(result["outcome"], Rules.Outcome.CRITICAL_SUCCESS, "натуральная 20 — крит. успех")
	eq(result["success"], true, "крит. успех — успех")
	eq(result["critical"], true, "critical=true")


func test_secondary_skill_contributes_half_rounded_down() -> void:
	eq(Rules.combined_value(4, 5), 6, "4 + floor(5/2) = 6")
	eq(Rules.combined_value(4, 4), 6, "4 + floor(4/2) = 6")
	eq(Rules.combined_value(0, 1), 0, "0 + floor(1/2) = 0")
	eq(Rules.combined_value(3), 3, "без вторичного навыка")

	# Граната: метание 4 + половина взрывчатки 5 = 6; 10 + 6 = 16.
	var hit: Dictionary = Rules.resolve(10, 4, 5, 16)
	eq(hit["total"], 16, "итог с вторичным навыком")
	eq(hit["outcome"], Rules.Outcome.SUCCESS, "16 против 16 — успех")
	var miss: Dictionary = Rules.resolve(10, 4, 5, 17)
	eq(miss["outcome"], Rules.Outcome.FAILURE, "16 против 17 — провал")


func test_modifier_shifts_total() -> void:
	var ok: Dictionary = Rules.resolve(5, 2, 0, 10, 3)
	eq(ok["total"], 10, "5 + 2 + 3 = 10")
	eq(ok["outcome"], Rules.Outcome.SUCCESS, "модификатор помогает")
	var bad: Dictionary = Rules.resolve(5, 2, 0, 11, 3)
	eq(bad["total"], 10, "5 + 2 + 3 = 10")
	eq(bad["outcome"], Rules.Outcome.FAILURE, "10 против 11 — провал")


func test_die_outside_range_is_clamped() -> void:
	var low: Dictionary = Rules.resolve(0, 0, 0, 10)
	eq(low["die"], 1, "0 приводится к 1")
	eq(low["outcome"], Rules.Outcome.CRITICAL_FAILURE, "приведённая 1 — крит. провал")
	var high: Dictionary = Rules.resolve(25, 0, 0, 999)
	eq(high["die"], 20, "25 приводится к 20")
	eq(high["outcome"], Rules.Outcome.CRITICAL_SUCCESS, "приведённая 20 — крит. успех")


func test_lucky_disables_critical_failure_and_resolves_by_total() -> void:
	# «Удачливый»: +1 к броску и crit_fail_max = 0 — натуральная 1 не крит. провал.
	var low: Dictionary = Rules.resolve(1, 2, 0, 10, 1, 0)
	eq(low["total"], 4, "1 + 2 + 1 = 4")
	eq(low["outcome"], Rules.Outcome.FAILURE, "низкая сумма — обычный провал")
	eq(low["critical"], false, "крит. провала нет")

	var high: Dictionary = Rules.resolve(1, 10, 0, 10, 1, 0)
	eq(high["total"], 12, "1 + 10 + 1 = 12")
	eq(high["outcome"], Rules.Outcome.SUCCESS, "при достаточной сумме натуральная 1 — успех")
	eq(high["success"], true, "success=true")


func test_unlucky_critical_failure_on_one_and_two() -> void:
	# «Неудачник»: −1 к броску и crit_fail_max = 2.
	var on_two: Dictionary = Rules.resolve(2, 10, 0, 5, -1, 2)
	eq(on_two["total"], 11, "2 + 10 − 1 = 11")
	eq(on_two["outcome"], Rules.Outcome.CRITICAL_FAILURE, "натуральная 2 при пороге 2 — крит. провал")
	eq(on_two["critical"], true, "critical=true")

	var on_three: Dictionary = Rules.resolve(3, 0, 0, 10, -1, 2)
	eq(on_three["outcome"], Rules.Outcome.FAILURE, "натуральная 3 — обычный провал")
	eq(on_three["critical"], false, "не критический")

	var on_twenty: Dictionary = Rules.resolve(20, 0, 0, 999, -1, 2)
	eq(on_twenty["outcome"], Rules.Outcome.CRITICAL_SUCCESS, "натуральная 20 всё ещё крит. успех")


func test_crit_fail_max_is_clamped() -> void:
	eq(Rules.resolve(1, 0, 0, 99, 0, -5)["outcome"], Rules.Outcome.FAILURE, "отрицательный порог не ломает проверку")
	eq(Rules.resolve(19, 0, 0, 99, 0, 99)["outcome"], Rules.Outcome.CRITICAL_FAILURE, "порог 99 ограничен 19")
	eq(Rules.resolve(20, 0, 0, 99, 0, 99)["outcome"], Rules.Outcome.CRITICAL_SUCCESS, "натуральная 20 остаётся крит. успехом")


func test_seeded_rng_sequence_is_repeatable() -> void:
	var first: RandomNumberGenerator = RandomNumberGenerator.new()
	var second: RandomNumberGenerator = RandomNumberGenerator.new()
	first.seed = 424242
	second.seed = 424242
	for index in range(16):
		var a: int = Rules.roll_die(first)
		var b: int = Rules.roll_die(second)
		expect(a >= 1 and a <= 20, "d20 в диапазоне 1..20 (шаг %d)" % index)
		eq(a, b, "одинаковый seed даёт одинаковый бросок (шаг %d)" % index)
