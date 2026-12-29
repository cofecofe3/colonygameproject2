extends "res://tests/test_case.gd"

const SkillCore := preload("res://scripts/core/skill_check.gd")
const GameScript := preload("res://scripts/autoload/game.gd")

const SEED_VALUE: int = 424242


func _new_game(seed_value: int) -> Variant:
	var game: Variant = GameScript.new()
	game.start_run(seed_value)
	return game


func _first_die(seed_value: int) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	return SkillCore.roll_die(rng)


func _seed_for_first_die(target: int) -> int:
	for seed_value in range(1, 5000):
		if _first_die(seed_value) == target:
			return seed_value
	expect(false, "не найден seed для первого броска d20 = %d" % target)
	return 1


func _check_once(
	actor: Dictionary,
	primary: StringName,
	difficulty: int = 10,
	secondary: StringName = &"",
	extra_modifier: int = 0,
	seed_value: int = SEED_VALUE
) -> Dictionary:
	var game: Variant = _new_game(seed_value)
	var result: Dictionary = game.check(actor, primary, difficulty, secondary, extra_modifier)
	game.free()
	return result


func _actor() -> Dictionary:
	return {
		"attributes": {"intellect": 4, "agility": 3, "strength": 5, "charisma": 2, "luck": 3},
		"skills": {"firearms": 3, "mechanics": 4, "perception": 3, "persuasion": 2},
		"perks": [],
	}


func test_game_check_uses_game_rng_and_skills_or_attributes() -> void:
	var game: Variant = _new_game(SEED_VALUE)
	var ref: RandomNumberGenerator = RandomNumberGenerator.new()
	ref.seed = SEED_VALUE
	var actor: Dictionary = _actor()

	var die1: int = SkillCore.roll_die(ref)
	var skill_result: Dictionary = game.check(actor, &"firearms", 12)
	eq(skill_result["die"], die1, "бросок из Game.rng с тем же seed")
	eq(skill_result["total"], die1 + 3, "навык firearms 3")
	eq(skill_result["primary"], &"firearms", "в результате есть primary")
	eq(skill_result["secondary"], &"", "в результате есть secondary")
	var expected_outcome: int = int(SkillCore.resolve(die1, 3, 0, 12)["outcome"])
	eq(skill_result["outcome"], expected_outcome, "исход совпадает с SkillCheck.resolve")

	var die2: int = SkillCore.roll_die(ref)
	var attr_result: Dictionary = game.check(actor, &"strength", 10)
	eq(attr_result["die"], die2, "второй бросок идёт из того же потока")
	eq(attr_result["total"], die2 + 5, "характеристика strength 5")
	game.free()


func test_game_check_secondary_and_extra_modifier() -> void:
	var game: Variant = _new_game(SEED_VALUE)
	var ref: RandomNumberGenerator = RandomNumberGenerator.new()
	ref.seed = SEED_VALUE
	var actor: Dictionary = _actor()

	var die1: int = SkillCore.roll_die(ref)
	var combined: Dictionary = game.check(actor, &"mechanics", 14, &"firearms")
	eq(combined["die"], die1, "бросок 1")
	eq(combined["total"], die1 + 4 + floori(3 / 2.0), "mechanics 4 + половина firearms 3")
	eq(combined["secondary"], &"firearms", "secondary сохранён")

	var die2: int = SkillCore.roll_die(ref)
	var aimed: Dictionary = game.check(actor, &"firearms", 10, &"", -2)
	eq(aimed["die"], die2, "бросок 2")
	eq(aimed["total"], die2 + 3 - 2, "ситуативный модификатор −2 (прицельный выстрел)")

	var die3: int = SkillCore.roll_die(ref)
	var unknown: Dictionary = game.check(actor, &"throwing", 10)
	eq(unknown["die"], die3, "бросок 3")
	eq(unknown["total"], die3, "неизвестный навык считается нулевым")
	game.free()


func test_lucky_through_game_check_disables_crit_fail_on_natural_one() -> void:
	var seed_one: int = _seed_for_first_die(1)
	var lucky_actor: Dictionary = {"skills": {"firearms": 10}, "perks": ["lucky"]}
	var lucky: Dictionary = _check_once(lucky_actor, &"firearms", 10, &"", 0, seed_one)
	eq(lucky["die"], 1, "натуральная 1")
	eq(lucky["total"], 12, "1 + 10 + 1 (lucky)")
	eq(lucky["outcome"], SkillCore.Outcome.SUCCESS, "при сумме >= DC натуральная 1 — успех")
	eq(lucky["critical"], false, "крит. провала нет")

	var plain_actor: Dictionary = {"skills": {"firearms": 10}, "perks": []}
	var plain: Dictionary = _check_once(plain_actor, &"firearms", 10, &"", 0, seed_one)
	eq(plain["die"], 1, "тот же бросок без перка")
	eq(plain["outcome"], SkillCore.Outcome.CRITICAL_FAILURE, "без lucky натуральная 1 — крит. провал")


func test_unlucky_through_game_check_crit_fails_on_two() -> void:
	var seed_two: int = _seed_for_first_die(2)
	var unlucky_actor: Dictionary = {"skills": {"firearms": 10}, "perks": ["unlucky"]}
	var unlucky: Dictionary = _check_once(unlucky_actor, &"firearms", 10, &"", 0, seed_two)
	eq(unlucky["die"], 2, "натуральная 2")
	eq(unlucky["total"], 11, "2 + 10 − 1 (unlucky)")
	eq(unlucky["outcome"], SkillCore.Outcome.CRITICAL_FAILURE, "unlucky: крит. провал на 1–2")
	eq(unlucky["critical"], true, "critical=true")

	var plain_actor: Dictionary = {"skills": {"firearms": 10}, "perks": []}
	var plain: Dictionary = _check_once(plain_actor, &"firearms", 10, &"", 0, seed_two)
	eq(plain["die"], 2, "тот же бросок без перка")
	eq(plain["outcome"], SkillCore.Outcome.SUCCESS, "без unlucky натуральная 2 — обычный успех")


func test_skill_and_attribute_perks_through_game_check() -> void:
	var die: int = _first_die(SEED_VALUE)
	var base: Dictionary = _actor()

	var obs: Dictionary = base.duplicate(true)
	obs["perks"] = ["observant"]
	eq(_check_once(obs, &"perception", 12)["total"], die + 3 + 2, "observant: +2 к perception")
	eq(_check_once(obs, &"firearms", 12)["total"], die + 3, "observant не помогает firearms")

	var silver: Dictionary = base.duplicate(true)
	silver["perks"] = ["silver_tongue"]
	eq(_check_once(silver, &"persuasion", 12)["total"], die + 2 + 2, "silver_tongue: +2 к persuasion")
	eq(_check_once(silver, &"perception", 12)["total"], die + 3, "silver_tongue не помогает perception")

	var strong: Dictionary = base.duplicate(true)
	strong["perks"] = ["strong"]
	eq(_check_once(strong, &"strength", 12)["total"], die + 5 + 2, "strong: +2 к проверке СИЛ")
	eq(_check_once(strong, &"agility", 12)["total"], die + 3, "strong не помогает ЛВК")

	var weak: Dictionary = base.duplicate(true)
	weak["perks"] = ["weak"]
	eq(_check_once(weak, &"strength", 12)["total"], die + 5 - 2, "weak: −2 к проверке СИЛ")
	eq(_check_once(weak, &"charisma", 12)["total"], die + 2, "weak не мешает ХАР")


func test_check_skill_delegates_to_check() -> void:
	var skills: Dictionary = {"firearms": 3, "mechanics": 2}
	var actor: Dictionary = {"skills": skills}
	var die: int = _first_die(SEED_VALUE)
	var via_check: Dictionary = _check_once(actor, &"firearms", 12, &"mechanics", 1)
	eq(via_check["die"], die, "бросок из общего потока")
	eq(via_check["total"], die + 3 + floori(2 / 2.0) + 1, "навык + половина вторичного + модификатор")

	var game: Variant = _new_game(SEED_VALUE)
	var via_legacy: Dictionary = game.check_skill(skills, &"firearms", 12, &"mechanics", 1)
	game.free()
	for key in ["die", "total", "difficulty", "outcome", "success", "critical", "primary", "secondary"]:
		eq(via_legacy[key], via_check[key], "check_skill совпадает с check по полю %s" % key)

	var plain_game: Variant = _new_game(SEED_VALUE)
	var plain: Dictionary = plain_game.check_skill(skills, &"firearms", 12)
	plain_game.free()
	eq(plain["die"], die, "старый API без перков")
	eq(plain["total"], die + 3, "старый API считает только навык")


func test_game_check_sequence_is_repeatable_with_same_seed() -> void:
	var actor: Dictionary = _actor()
	var first: Variant = _new_game(777)
	var second: Variant = _new_game(777)
	for step in range(8):
		var a: Dictionary = first.check(actor, &"firearms", 12)
		var b: Dictionary = second.check(actor, &"firearms", 12)
		eq(a["die"], b["die"], "одинаковый seed — одинаковый бросок (шаг %d)" % step)
		eq(a["total"], b["total"], "одинаковый итог (шаг %d)" % step)
		eq(a["outcome"], b["outcome"], "одинаковый исход (шаг %d)" % step)
	first.free()
	second.free()
