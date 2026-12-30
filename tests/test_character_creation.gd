extends "res://tests/test_case.gd"

const Rules := preload("res://scripts/core/character_rules.gd")
const PRESETS_PATH := "res://data/characters/presets.json"
const PERKS_DIR := "res://data/perks"
const CREATION_SCENE := preload("res://scenes/character_creation/character_creation.tscn")


func _presets_data() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_PATH))
	return parsed if parsed is Dictionary else {}


func _perks_data() -> Dictionary:
	var result: Dictionary = {}
	for perk_id in Rules.PERK_IDS:
		var path: String = "%s/%s.json" % [PERKS_DIR, perk_id]
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			result[perk_id] = parsed
	return result


func _valid_attributes() -> Dictionary:
	return {"intellect": 6, "agility": 4, "strength": 3, "charisma": 3, "luck": 2}


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func test_attribute_adjust_helpers_keep_pool_range_and_purity() -> void:
	var attrs: Dictionary = Rules.starting_attributes()
	eq(Rules.attribute_points_left(attrs), 8, "старт: 8 свободных очков")
	eq(Rules.can_adjust_attribute(attrs, "intellect", 1), true, "можно повысить с запасом")
	eq(Rules.can_adjust_attribute(attrs, "intellect", -1), true, "можно снизить до 1")
	eq(Rules.can_adjust_attribute(attrs, "speed", 1), false, "неизвестная характеристика")
	eq(Rules.can_adjust_attribute(attrs, "intellect", 2), false, "шаг только ±1")

	var raised: Dictionary = Rules.adjust_attribute(attrs, "intellect", 1)
	eq(int(raised["intellect"]), 3, "intellect 3 после +1")
	eq(int(attrs["intellect"]), 2, "исходный словарь не мутирован")
	eq(Rules.attribute_points_left(raised), 7, "после +1 осталось 7")
	var lowered: Dictionary = Rules.adjust_attribute(attrs, "intellect", -1)
	eq(int(lowered["intellect"]), 1, "intellect 1 после −1")
	eq(Rules.attribute_points_left(lowered), 9, "снижение ниже 2 вернуло очко")

	var spent: Dictionary = Rules.starting_attributes()
	for attribute in Rules.ATTRIBUTES:
		spent = Rules.adjust_attribute(spent, attribute, 1)
	eq(Rules.attribute_points_left(spent), 3, "после +1 ко всем осталось 3")
	while Rules.attribute_points_left(spent) > 0:
		spent = Rules.adjust_attribute(spent, "intellect", 1)
	eq(Rules.validate_attributes(spent).is_empty(), true, "распределённые 8 очков валидны")
	eq(Rules.can_adjust_attribute(spent, "intellect", 1), false, "нет очков на повышение")
	eq(Rules.adjust_attribute(spent, "luck", 1), spent, "перебор отклоняется без изменений")

	var maxed: Dictionary = {"intellect": 6, "agility": 3, "strength": 3, "charisma": 3, "luck": 3}
	eq(Rules.can_adjust_attribute(maxed, "intellect", 1), false, "выше 6 нельзя")
	var minned: Dictionary = {"intellect": 1, "agility": 4, "strength": 4, "charisma": 4, "luck": 5}
	eq(Rules.can_adjust_attribute(minned, "intellect", -1), false, "ниже 1 нельзя")
	eq(Rules.adjust_attribute(minned, "intellect", -1), minned, "минимум не пробивается")


func test_perk_toggle_summary_budget_negatives_and_exclusivity() -> void:
	var presets: Dictionary = _presets_data()
	var perks: Dictionary = _perks_data()
	var admin: Dictionary = {"preset": "preset_admin", "perks": []}

	var with_lucky: Dictionary = Rules.toggle_perk(admin, "lucky", presets, perks)
	eq(with_lucky.get("perks", []), ["lucky"], "admin: lucky за 2 очка")
	var summary: Dictionary = Rules.perk_points_summary(with_lucky, presets, perks)
	eq(summary["budget"], 2, "admin: бюджет 2")
	eq(summary["spent"], 2, "admin: потрачено 2")
	eq(summary["left"], 0, "admin: осталось 0")
	eq(summary["negatives"], 0, "admin: негативных нет")
	eq(Rules.toggle_perk(with_lucky, "strong", presets, perks).get("perks", []), ["lucky"], "перебор отклонён")
	eq(Rules.toggle_perk(with_lucky, "lucky", presets, perks).get("perks", []), [], "повторный выбор снимает перк")

	var with_weak: Dictionary = Rules.toggle_perk(admin, "weak", presets, perks)
	summary = Rules.perk_points_summary(with_weak, presets, perks)
	eq(summary["spent"], -1, "негативный перк даёт +1 очко")
	eq(summary["negatives"], 1, "негативных 1")
	var weak_then_strong: Dictionary = Rules.toggle_perk(with_weak, "strong", presets, perks)
	eq(weak_then_strong.get("perks", []), ["weak"], "strong/weak несовместимы")
	var weak_then_unlucky: Dictionary = Rules.toggle_perk(with_weak, "unlucky", presets, perks)
	eq(weak_then_unlucky.get("perks", []), ["weak"], "второй негативный перк запрещён")
	var weak_then_tough: Dictionary = Rules.toggle_perk(with_weak, "tough", presets, perks)
	eq(weak_then_tough.get("perks", []), ["weak", "tough"], "негативный перк оплачивает tough")

	var mechanic: Dictionary = {"preset": "preset_mechanic", "perks": []}
	eq(Rules.toggle_perk(mechanic, "lucky", presets, perks).get("perks", []), [], "mechanic: lucky за 2 при пуле 1")
	var silver: Dictionary = Rules.toggle_perk(mechanic, "silver_tongue", presets, perks)
	eq(silver.get("perks", []), ["silver_tongue"], "mechanic: silver_tongue за 1")

	var soldier: Dictionary = {"preset": "preset_soldier", "perks": []}
	eq(Rules.toggle_perk(soldier, "tough", presets, perks).get("perks", []), [], "soldier: tough без очков нельзя")
	var soldier_weak: Dictionary = Rules.toggle_perk(soldier, "weak", presets, perks)
	var soldier_both: Dictionary = Rules.toggle_perk(soldier_weak, "tough", presets, perks)
	eq(soldier_both.get("perks", []), ["weak", "tough"], "soldier: weak даёт очко на tough")
	eq(Rules.toggle_perk(soldier_weak, "weak", presets, perks).get("perks", []), [], "soldier: weak можно снять")
	eq(Rules.toggle_perk(soldier_both, "weak", presets, perks).get("perks", []), ["weak", "tough"], "нельзя снять weak, оставив неоплаченный tough")

	var locked: Dictionary = {"preset": "preset_mechanic", "perks": ["lucky", "weak"]}
	eq(Rules.toggle_perk(locked, "weak", presets, perks).get("perks", []), ["lucky", "weak"], "нельзя оставить lucky сверх пула")
	eq(Rules.toggle_perk(locked, "lucky", presets, perks).get("perks", []), ["weak"], "lucky снимается, weak остаётся")
	eq(Rules.toggle_perk(admin, "flight", presets, perks).get("perks", []), [], "неизвестный перк не добавляется")


func test_make_and_validate_actor_for_all_presets() -> void:
	var presets: Dictionary = _presets_data()
	var perks: Dictionary = _perks_data()
	var builds: Dictionary = {
		"preset_admin": ["lucky"],
		"preset_mechanic": ["silver_tongue"],
		"preset_soldier": ["weak", "tough"],
	}
	for preset_id in Rules.PRESET_IDS:
		var actor: Dictionary = Rules.make_actor(preset_id, _valid_attributes(), builds[preset_id], presets)
		eq(Rules.validate_actor(actor, presets, perks).is_empty(), true, "%s: валидная сборка" % preset_id)
		eq(actor["preset"], preset_id, "%s: пресет сохранён" % preset_id)
		eq(actor["skills"], Rules.preset_skills(preset_id, presets), "%s: навыки из presets.json" % preset_id)
		for skill in actor["skills"].values():
			expect(typeof(skill) == TYPE_INT, "%s: навык — целое число" % preset_id)
		var modified: Dictionary = actor.duplicate(true)
		(modified["attributes"] as Dictionary)["intellect"] = 7
		expect(Rules.validate_actor(modified, presets, perks).has("attribute_range:intellect"), "%s: диапазон 1–6" % preset_id)
		var low: Dictionary = actor.duplicate(true)
		(low["attributes"] as Dictionary)["intellect"] = 2
		expect(Rules.validate_actor(low, presets, perks).has("attribute_total:14"), "%s: нехватка очков" % preset_id)
		var wrong_skills: Dictionary = actor.duplicate(true)
		(wrong_skills["skills"] as Dictionary)["firearms"] = 99
		expect(Rules.validate_actor(wrong_skills, presets, perks).has("skills_mismatch"), "%s: навыки должны совпадать с пресетом" % preset_id)
		var missing: Dictionary = actor.duplicate(true)
		missing.erase("skills")
		expect(Rules.validate_actor(missing, presets, perks).has("skills_missing"), "%s: skills обязательны" % preset_id)
		missing = actor.duplicate(true)
		missing.erase("attributes")
		expect(Rules.validate_actor(missing, presets, perks).has("attributes_missing"), "%s: attributes обязательны" % preset_id)

	var admin_over: Dictionary = Rules.make_actor("preset_admin", _valid_attributes(), ["lucky", "strong"], presets)
	expect(Rules.validate_actor(admin_over, presets, perks).has("perk_points_exceeded:3/2"), "перебор очков перков")
	var two_negatives: Dictionary = Rules.make_actor("preset_admin", _valid_attributes(), ["unlucky", "weak"], presets)
	expect(Rules.validate_actor(two_negatives, presets, perks).has("perk_negative_limit"), "два негативных перка")
	var exclusive: Dictionary = Rules.make_actor("preset_admin", _valid_attributes(), ["strong", "weak"], presets)
	expect(Rules.validate_actor(exclusive, presets, perks).has("perk_exclusive:strong/weak"), "strong/weak несовместимы")
	var lucky_unlucky: Dictionary = Rules.make_actor("preset_admin", _valid_attributes(), ["lucky", "unlucky"], presets)
	expect(Rules.validate_actor(lucky_unlucky, presets, perks).has("perk_exclusive:lucky/unlucky"), "lucky/unlucky несовместимы")
	var duplicate: Dictionary = Rules.make_actor("preset_admin", _valid_attributes(), ["tough", "tough"], presets)
	expect(Rules.validate_actor(duplicate, presets, perks).has("perk_duplicate:tough"), "дубликат перка")
	var ghost: Dictionary = Rules.make_actor("preset_ghost", _valid_attributes(), [], presets)
	expect(Rules.validate_actor(ghost, presets, perks).has("preset_unknown:preset_ghost"), "неизвестный пресет")


func test_creation_screen_blocks_invalid_confirmation() -> void:
	var screen: Control = CREATION_SCENE.instantiate()
	_root().add_child(screen)
	var captured: Array = []
	screen.connect(&"confirmed", func(actor: Dictionary) -> void: captured.append(actor))

	eq(screen.call("confirm"), {}, "недораспределённые характеристики не подтверждаются")
	eq(captured.size(), 0, "сигнал не отправлен при нехватке очков")
	screen.call("adjust_attribute", "intellect", 1)
	eq(screen.call("confirm"), {}, "7 свободных очков — подтверждение запрещено")

	_distribute_valid_attributes(screen)
	screen.call("select_preset", "preset_admin")
	screen.call("toggle_perk", "lucky")
	screen.call("toggle_perk", "strong")
	screen.call("toggle_perk", "unlucky")
	var actor: Dictionary = screen.call("confirm")
	eq(actor.get("perks", []), ["lucky"], "невалидные перки не попадают в сборку админа")

	screen.call("select_preset", "preset_soldier")
	screen.call("toggle_perk", "tough")
	eq(screen.call("confirm").get("perks", []), [], "солдат: tough без негативного перка отклонён")
	screen.call("toggle_perk", "weak")
	screen.call("toggle_perk", "tough")
	eq(screen.call("confirm").get("perks", []), ["weak", "tough"], "солдат: weak+tough приняты")

	screen.call("reset")
	eq(screen.call("confirm"), {}, "после reset характеристики снова не распределены")
	free_screen(screen)


func test_creation_screen_all_presets_confirm_into_game_state() -> void:
	var game: Node = _root().get_node("Game")
	var screen: Control = CREATION_SCENE.instantiate()
	_root().add_child(screen)
	var captured: Array = []
	screen.connect(&"confirmed", func(actor: Dictionary) -> void: captured.append(actor))

	_distribute_valid_attributes(screen)
	var builds: Dictionary = {
		"preset_admin": [["lucky"]],
		"preset_mechanic": [["silver_tongue"]],
		"preset_soldier": [["weak"], ["tough"]],
	}
	var expected_perks: Dictionary = {
		"preset_admin": ["lucky"],
		"preset_mechanic": ["silver_tongue"],
		"preset_soldier": ["weak", "tough"],
	}
	for preset_id in Rules.PRESET_IDS:
		screen.call("select_preset", preset_id)
		for step in builds[preset_id]:
			for perk_id in step:
				screen.call("toggle_perk", perk_id)
		captured.clear()
		var actor: Dictionary = screen.call("confirm")
		eq(actor.get("preset", ""), preset_id, "%s: подтверждён" % preset_id)
		eq(captured.size(), 1, "%s: сигнал confirmed" % preset_id)
		eq(actor.get("perks", []), expected_perks[preset_id], "%s: выбранные перки" % preset_id)
		eq(actor.get("attributes", {}), _valid_attributes(), "%s: характеристики" % preset_id)
		eq(actor.get("skills", {}), Rules.preset_skills(preset_id, _presets_data()), "%s: навыки пресета" % preset_id)
		eq(Rules.validate_actor(actor, _presets_data(), _perks_data()).is_empty(), true, "%s: актор валиден" % preset_id)

		game.start_run(777)
		game.set_actor(actor)
		var state_actor: Dictionary = game.state.get("actor", {})
		eq(state_actor.get("preset", ""), preset_id, "%s: пресет в Game.state" % preset_id)
		eq(state_actor.get("attributes", {}), _valid_attributes(), "%s: характеристики в Game.state" % preset_id)
		eq(state_actor.get("skills", {}), Rules.preset_skills(preset_id, _presets_data()), "%s: навыки в Game.state" % preset_id)
		eq(state_actor.get("perks", []), expected_perks[preset_id], "%s: перки в Game.state" % preset_id)
	free_screen(screen)


## Распределить 8 очков: ИНТ 6, ЛВК 4, СИЛ 3, ХАР 3, УДАЧ 2 (сумма 18).
func _distribute_valid_attributes(screen: Control) -> void:
	var steps: Array = [["intellect", 4], ["agility", 2], ["strength", 1], ["charisma", 1]]
	for pair in steps:
		for step in range(int(pair[1])):
			screen.call("adjust_attribute", String(pair[0]), 1)


func free_screen(screen: Control) -> void:
	if is_instance_valid(screen):
		screen.free()
