extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CombatPreviewCore := preload("res://scripts/core/combat_preview.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const SkillCore := preload("res://scripts/core/skill_check.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const WEAPONS_DIR := "res://data/weapons"
const PERKS_DIR := "res://data/perks"

var _perks_cache: Dictionary = {}
var _weapons_cache: Dictionary = {}


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


func _weapons() -> Dictionary:
	if _weapons_cache.is_empty():
		var dir: DirAccess = DirAccess.open(WEAPONS_DIR)
		if dir != null:
			var files: PackedStringArray = dir.get_files()
			files.sort()
			for file_name in files:
				if not file_name.ends_with(".json"):
					continue
				var data: Dictionary = _load_json("%s/%s" % [WEAPONS_DIR, file_name])
				if data.is_empty():
					continue
				_weapons_cache[String(data.get("id", file_name.get_basename()))] = data
	return _weapons_cache


func _perks() -> Dictionary:
	if _perks_cache.is_empty():
		for perk_id in CharacterCore.PERK_IDS:
			var data: Dictionary = _load_json("%s/%s.json" % [PERKS_DIR, perk_id])
			if not data.is_empty():
				_perks_cache[perk_id] = data
	return _perks_cache


func _catalog() -> Dictionary:
	return {"weapons": _weapons().duplicate(true), "perks": _perks().duplicate(true)}


func _fighter(
	unit_id: String,
	team: String,
	cell: Vector2i,
	hp: int,
	weapon_id: String,
	skills: Dictionary = {},
	perks: Array = [],
	attributes: Dictionary = {}
) -> Dictionary:
	return {
		"id": unit_id,
		"team": team,
		"cell": cell,
		"hp": hp,
		"max_hp": hp,
		"weapon_id": weapon_id,
		"skills": skills.duplicate(true),
		"perks": perks.duplicate(),
		"attributes": attributes.duplicate(true),
		"grenades": 0,
	}


func _state(units: Array, obstacles: Array = []) -> Dictionary:
	return CombatCore.create_state(units, obstacles, _catalog())


func _actor_of(state: Dictionary, unit_id: String) -> Dictionary:
	return CombatCore.actor_for(CombatCore.get_unit(state, unit_id))


func _expected_check(
	actor: Dictionary,
	primary: StringName,
	secondary: StringName,
	difficulty: int,
	extra_modifier: int
) -> Dictionary:
	var primary_value: int = CharacterCore.actor_value(actor, primary)
	var secondary_value: int = 0
	if secondary != &"":
		secondary_value = CharacterCore.actor_value(actor, secondary)
	var profile: Dictionary = CharacterCore.build_check_profile(
		actor, primary, secondary, extra_modifier, _perks()
	)
	return SkillCore.outcome_counts(
		primary_value,
		secondary_value,
		difficulty,
		int(profile["modifier"]),
		int(profile["crit_fail_max"])
	)


func test_skill_check_outcome_counts_matches_resolve_over_all_faces() -> void:
	var cases: Array = [
		[3, 1, 12, -2, 1],
		[0, 0, 10, 0, 1],
		[2, 4, 10, 1, 0],
		[1, 2, 13, -1, 2],
	]
	for case_value in cases:
		var case_data: Array = case_value
		var primary: int = int(case_data[0])
		var secondary: int = int(case_data[1])
		var difficulty: int = int(case_data[2])
		var modifier: int = int(case_data[3])
		var crit_fail_max: int = int(case_data[4])
		var counts: Dictionary = SkillCore.outcome_counts(
			primary, secondary, difficulty, modifier, crit_fail_max
		)
		var expected: Dictionary = {}
		for die in range(1, SkillCore.DIE_SIDES + 1):
			var result: Dictionary = SkillCore.resolve(
				die, primary, secondary, difficulty, modifier, crit_fail_max
			)
			var outcome: int = int(result["outcome"])
			expected[outcome] = int(expected.get(outcome, 0)) + 1
		var crit_fail: int = int(expected.get(SkillCore.Outcome.CRITICAL_FAILURE, 0))
		var failure: int = int(expected.get(SkillCore.Outcome.FAILURE, 0))
		var success: int = int(expected.get(SkillCore.Outcome.SUCCESS, 0))
		var crit_success: int = int(expected.get(SkillCore.Outcome.CRITICAL_SUCCESS, 0))
		eq(int(counts["critical_failure_count"]), crit_fail, "крит. провалы d20")
		eq(int(counts["failure_count"]), failure, "провалы d20")
		eq(int(counts["success_count"]), success + crit_success, "успехи включая крит")
		eq(int(counts["critical_success_count"]), crit_success, "крит. успехи d20")
		eq(int(counts["failure"]) + int(counts["success"]), SkillCore.DIE_SIDES - crit_success - crit_fail, "обычные исходы")
		eq(int(counts["success_percent"]), roundi(100.0 * (success + crit_success) / SkillCore.DIE_SIDES), "процент успеха")
		eq(int(counts["critical_success_percent"]), roundi(100.0 * crit_success / SkillCore.DIE_SIDES), "процент крит. успеха")
		eq(int(counts["critical_failure_percent"]), roundi(100.0 * crit_fail / SkillCore.DIE_SIDES), "процент крит. провала")
		eq(int(counts["success_count"]) + int(counts["failure_count"]) + int(counts["critical_failure_count"]), SkillCore.DIE_SIDES, "сумма исходов = 20")


func test_forecast_shot_aimed_cover_and_no_mutation() -> void:
	var player: Dictionary = _fighter(
		"player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 14, "wpn_pistol",
		{"firearms": 3}, ["lucky"], {"agility": 2, "strength": 2}
	)
	var enemy: Dictionary = _fighter(
		"enemy_1", CombatCore.TEAM_ENEMY, Vector2i(5, 2), 6, "wpn_pistol",
		{"firearms": 1}, [], {"agility": 2, "strength": 2}
	)
	var base_state: Dictionary = _state([player, enemy])
	var snapshot: Dictionary = base_state.duplicate(true)
	var actor: Dictionary = _actor_of(base_state, "player")

	var normal: Dictionary = CombatPreviewCore.forecast_shot(base_state, "player", "enemy_1", false)
	var expected_normal: Dictionary = _expected_check(actor, &"firearms", &"", 10, 0)
	eq(String(normal.get("action", "")), "shot", "действие обычного выстрела")
	eq(String(normal.get("primary", "")), "firearms", "основной навык выстрела")
	eq(String(normal.get("secondary", "")), "", "вторичного навыка нет")
	eq(int(normal.get("difficulty", 0)), 10, "DC выстрела без укрытия")
	eq(int(normal.get("ap_cost", 0)), 1, "стоимость обычного выстрела")
	eq(int(normal.get("base_damage", 0)), 3, "урон пистолета")
	eq(int(normal.get("damage_success", 0)), 3, "урон при успехе")
	eq(int(normal.get("damage_crit", 0)), 6, "урон при крите")
	eq(int(normal.get("modifier", 0)), 1, "модификатор lucky")
	eq(bool(normal.get("jams_on_critical_failure", true)), false, "lucky отключает крит. провал")
	eq(int(normal.get("success_percent", -1)), int(expected_normal["success_percent"]), "шанс успеха")
	eq(int(normal.get("critical_success_percent", -1)), int(expected_normal["critical_success_percent"]), "шанс крит. успеха")
	eq(int(normal.get("critical_failure_percent", -1)), int(expected_normal["critical_failure_percent"]), "шанс крит. провала")
	eq(base_state, snapshot, "прогноз выстрела не мутирует состояние")

	var aimed: Dictionary = CombatPreviewCore.forecast_shot(base_state, "player", "enemy_1", true)
	var expected_aimed: Dictionary = _expected_check(actor, &"firearms", &"", 10, CombatCore.AIMED_MODIFIER)
	eq(String(aimed.get("action", "")), "aimed_shot", "действие прицельного выстрела")
	eq(int(aimed.get("ap_cost", 0)), 2, "стоимость прицельного выстрела")
	eq(int(aimed.get("extra_modifier", 0)), CombatCore.AIMED_MODIFIER, "прицельный модификатор −2")
	eq(int(aimed.get("modifier", 0)), -1, "модификатор броска с lucky −2")
	eq(int(aimed.get("base_damage", 0)), 5, "урон прицельного +2")
	eq(int(aimed.get("damage_success", 0)), 5, "урон прицельного при успехе")
	eq(int(aimed.get("damage_crit", 0)), 10, "крит прицельного (урон+2)×2")
	eq(int(aimed.get("success_percent", -1)), int(expected_aimed["success_percent"]), "шанс прицельного")
	eq(base_state, snapshot, "прогноз прицельного не мутирует состояние")

	var half_state: Dictionary = _state([player, enemy], [{"cell": Vector2i(3, 2), "cover": CombatCore.COVER_HALF}])
	var half: Dictionary = CombatPreviewCore.forecast_shot(half_state, "player", "enemy_1", false)
	eq(int(half.get("difficulty", 0)), 12, "half-укрытие повышает DC до 12")
	eq(int(half.get("cover_bonus", -1)), 2, "бонус half-укрытия")
	var expected_half: Dictionary = _expected_check(actor, &"firearms", &"", 12, 0)
	eq(int(half.get("success_percent", -1)), int(expected_half["success_percent"]), "шанс с half-укрытием")
	var half_aimed: Dictionary = CombatPreviewCore.forecast_shot(half_state, "player", "enemy_1", true)
	eq(int(half_aimed.get("difficulty", 0)), 12, "прицельный учитывает укрытие")
	eq(int(half_aimed.get("modifier", 0)), -1, "прицельный −2 с lucky")

	var full_state: Dictionary = _state([player, enemy], [{"cell": Vector2i(3, 2), "cover": CombatCore.COVER_FULL}])
	eq(CombatPreviewCore.forecast_shot(full_state, "player", "enemy_1", false).is_empty(), true, "full блокирует LOS — прогноза нет")

	var unlucky_player: Dictionary = _fighter(
		"player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 14, "wpn_pistol",
		{"firearms": 1}, ["unlucky"]
	)
	var unlucky_state: Dictionary = _state([unlucky_player, enemy])
	var unlucky: Dictionary = CombatPreviewCore.forecast_shot(unlucky_state, "player", "enemy_1", false)
	eq(bool(unlucky.get("jams_on_critical_failure", false)), true, "unlucky может заклинить оружие")
	eq(int(unlucky.get("critical_failure_percent", -1)), 10, "unlucky: крит. провал на 1–2")

	var low_ap_state: Dictionary = base_state.duplicate(true)
	for unit_value in (low_ap_state.get("units", []) as Array):
		if String((unit_value as Dictionary).get("id", "")) == "player":
			(unit_value as Dictionary)["ap"] = 1
	eq(CombatPreviewCore.forecast_shot(low_ap_state, "player", "enemy_1", true).is_empty(), true, "прицельный требует 2 AP")
	expect(not CombatPreviewCore.forecast_shot(low_ap_state, "player", "enemy_1", false).is_empty(), "обычный выстрел доступен с 1 AP")


func test_forecast_melee_attack_choice_and_perk_damage() -> void:
	var player: Dictionary = _fighter(
		"player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 14, "wpn_pistol",
		{"melee": 2, "firearms": 3}, ["strong"], {"strength": 4}
	)
	var enemy: Dictionary = _fighter(
		"enemy_1", CombatCore.TEAM_ENEMY, Vector2i(2, 3), 10, "wpn_pistol",
		{"melee": 1}, [], {"strength": 2}
	)
	var state: Dictionary = _state([player, enemy])
	var snapshot: Dictionary = state.duplicate(true)
	var actor: Dictionary = _actor_of(state, "player")
	var melee: Dictionary = CombatPreviewCore.forecast_melee(state, "player", "enemy_1")
	var expected: Dictionary = _expected_check(actor, &"melee", &"", 10, 0)
	eq(String(melee.get("action", "")), "melee", "ближний бой как действие")
	eq(String(melee.get("primary", "")), "melee", "навык ближнего боя")
	eq(int(melee.get("difficulty", 0)), 10, "DC ближнего боя 10")
	eq(int(melee.get("ap_cost", 0)), 1, "стоимость ближнего боя")
	eq(int(melee.get("base_damage", 0)), 4, "урон пистолета + strong")
	eq(int(melee.get("damage_success", 0)), 4, "урон успеха в ближнем бою")
	eq(int(melee.get("damage_crit", 0)), 8, "крит ×2 в ближнем бою")
	eq(int(melee.get("success_percent", -1)), int(expected["success_percent"]), "шанс ближнего боя")
	eq(melee.get("jams_on_critical_failure", true), false, "ближний бой не клинит")
	eq(CombatPreviewCore.forecast_attack(state, "player", "enemy_1"), melee, "атака в контакте выбирает ближний бой")
	eq(CombatPreviewCore.forecast_shot(state, "player", "enemy_1", false).is_empty(), true, "выстрел в контакте запрещён")
	eq(state, snapshot, "прогноз ближнего боя не мутирует состояние")

	var weak_player: Dictionary = _fighter(
		"player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 14, "wpn_pistol",
		{"melee": 1}, ["weak"], {"strength": 1}
	)
	var weak_state: Dictionary = _state([weak_player, enemy])
	var weak_melee: Dictionary = CombatPreviewCore.forecast_melee(weak_state, "player", "enemy_1")
	eq(int(weak_melee.get("base_damage", 0)), 2, "weak снижает урон ближнего боя до 2")

	var far_enemy: Dictionary = _fighter("enemy_1", CombatCore.TEAM_ENEMY, Vector2i(5, 2), 6, "wpn_pistol")
	var far_state: Dictionary = _state([player, far_enemy])
	var shot: Dictionary = CombatPreviewCore.forecast_attack(far_state, "player", "enemy_1")
	eq(String(shot.get("action", "")), "shot", "вне контакта атака выбирает выстрел")


func test_forecast_push_escape_grenade_and_repair_match_core_rules() -> void:
	var player: Dictionary = _fighter(
		"player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 14, "wpn_pistol",
		{"strength": 2, "throwing": 2, "explosives": 2, "mechanics": 3, "firearms": 1},
		[], {"agility": 3, "strength": 4}
	)
	player["grenades"] = 2
	var enemy: Dictionary = _fighter(
		"enemy_1", CombatCore.TEAM_ENEMY, Vector2i(3, 2), 10, "wpn_pistol",
		{"firearms": 1}, [], {"agility": 2, "strength": 2}
	)
	var enemy_far: Dictionary = _fighter(
		"enemy_2", CombatCore.TEAM_ENEMY, Vector2i(9, 9), 8, "wpn_pistol",
		{}, [], {"agility": 1, "strength": 1}
	)
	var state: Dictionary = _state([player, enemy, enemy_far])
	var snapshot: Dictionary = state.duplicate(true)
	var player_actor: Dictionary = _actor_of(state, "player")
	var enemy_actor: Dictionary = _actor_of(state, "enemy_1")

	var push: Dictionary = CombatPreviewCore.forecast_push(state, "player", "enemy_1")
	var push_difficulty: int = CombatCore.opposed_difficulty(
		state, player_actor, enemy_actor, &"strength", CombatCore.PUSH_BASE_DIFFICULTY
	)
	var push_expected: Dictionary = _expected_check(player_actor, &"strength", &"", push_difficulty, 0)
	eq(String(push.get("action", "")), "push", "действие толчка")
	eq(int(push.get("difficulty", 0)), 12, "сложность толчка 10 + min(СИЛ 4, СИЛ 2)")
	eq(int(push.get("difficulty", 0)), push_difficulty, "сложность толчка совпадает с ядром")
	eq(push.get("from_cell", null), Vector2i(3, 2), "толчок: от клетки цели")
	eq(push.get("to_cell", null), Vector2i(4, 2), "толчок: клетка сдвига")
	eq(int(push.get("ap_cost", 0)), 1, "стоимость толчка")
	eq(int(push.get("success_percent", -1)), int(push_expected["success_percent"]), "шанс толчка")

	var move_forecast: Dictionary = CombatPreviewCore.forecast_move(state, "player", Vector2i(1, 2))
	eq(String(move_forecast.get("action", "")), "move", "прогноз перемещения")
	eq(int(move_forecast.get("ap_cost", 0)), 1, "стоимость перемещения")
	eq(move_forecast.get("target_cell", null), Vector2i(1, 2), "цель перемещения")
	var path_value: Variant = move_forecast.get("path", [])
	expect(path_value is Array and not (path_value as Array).is_empty(), "путь перемещения из ядра")
	var escapes_value: Variant = move_forecast.get("escapes", [])
	expect(escapes_value is Array and (escapes_value as Array).size() == 1, "побег из контакта показывает автоатаку")
	if escapes_value is Array and not (escapes_value as Array).is_empty():
		var escape: Dictionary = (escapes_value as Array)[0]
		var dodge_difficulty: int = CombatCore.opposed_difficulty(
			state, player_actor, enemy_actor, &"agility", CombatCore.DODGE_BASE_DIFFICULTY
		)
		var escape_expected: Dictionary = _expected_check(player_actor, &"agility", &"", dodge_difficulty, 0)
		eq(String(escape.get("action", "")), "escape", "тип прогноза автоатаки")
		eq(String(escape.get("attacker_id", "")), "enemy_1", "атакующий при побеге")
		eq(int(escape.get("difficulty", 0)), dodge_difficulty, "сложность уклонения")
		eq(int(escape.get("difficulty", 0)), 12, "уклонение 10 + min(ЛВК 3, ЛВК 2)")
		eq(int(escape.get("success_percent", -1)), int(escape_expected["success_percent"]), "шанс уклонения")
		eq(int(escape.get("damage", 0)), 1, "слабый урон автоатаки 3/2 вниз")
	eq(CombatPreviewCore.forecast_move(state, "player", Vector2i(10, 10)).is_empty(), true, "недостижимая клетка без прогноза")

	var grenade_target: Vector2i = Vector2i(4, 2)
	var grenade: Dictionary = CombatPreviewCore.forecast_grenade(state, "player", grenade_target)
	var grenade_expected: Dictionary = _expected_check(
		player_actor, &"throwing", &"explosives", CombatCore.GRENADE_DIFFICULTY, 0
	)
	eq(String(grenade.get("action", "")), "grenade", "действие гранаты")
	eq(String(grenade.get("primary", "")), "throwing", "основной навык гранаты")
	eq(String(grenade.get("secondary", "")), "explosives", "вторичный навык гранаты")
	eq(int(grenade.get("difficulty", 0)), 12, "DC гранаты 12")
	eq(int(grenade.get("ap_cost", 0)), 2, "стоимость гранаты 2 AP")
	eq(int(grenade.get("full_damage", 0)), CombatCore.grenade_full_damage(player_actor), "урон в эпицентре из ядра")
	eq(int(grenade.get("full_damage", 0)), 7, "урон гранаты 6 + explosives/2")
	eq(int(grenade.get("half_damage", 0)), 3, "урон рядом вдвое меньше вниз")
	eq(grenade.get("blast_cells", null), CombatCore.grenade_blast_cells(grenade_target), "клетки взрыва из ядра")
	eq(grenade.get("scatter_cells", null), CombatCore.grenade_scatter_cells(state, grenade_target), "клетки разброса из ядра")
	eq(int(grenade.get("success_percent", -1)), int(grenade_expected["success_percent"]), "шанс гранаты")
	eq(CombatPreviewCore.forecast_grenade(state, "player", Vector2i(2, 2)).is_empty(), true, "граната в свою клетку недоступна")
	eq(CombatPreviewCore.forecast_grenade(state, "player", Vector2i(2, 7)).is_empty(), true, "граната дальше радиуса недоступна")
	eq(state, snapshot, "прогноз толчка/побега/гранаты не мутирует состояние")

	var repair_unit: Dictionary = _fighter(
		"player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 14, "wpn_pistol",
		{"mechanics": 3, "firearms": 2}, [], {}
	)
	repair_unit["jammed"] = true
	var repair_state: Dictionary = _state([repair_unit, enemy_far])
	var repair_actor: Dictionary = _actor_of(repair_state, "player")
	var repair: Dictionary = CombatPreviewCore.forecast_repair_jam(repair_state, "player")
	var repair_expected: Dictionary = _expected_check(
		repair_actor, &"mechanics", &"firearms", CombatCore.JAM_REPAIR_DIFFICULTY, 0
	)
	eq(String(repair.get("action", "")), "repair_jam", "действие починки клина")
	eq(String(repair.get("primary", "")), "mechanics", "основной навык починки")
	eq(String(repair.get("secondary", "")), "firearms", "вторичный навык починки")
	eq(int(repair.get("difficulty", 0)), 12, "DC починки 12")
	eq(int(repair.get("ap_cost", 0)), 1, "стоимость починки 1 AP")
	eq(int(repair.get("success_percent", -1)), int(repair_expected["success_percent"]), "шанс починки")
	eq(CombatPreviewCore.forecast_repair_jam(_state([player, enemy_far]), "player").is_empty(), true, "без клина починка недоступна")
	var permanent: Dictionary = repair_state.duplicate(true)
	for unit_value in (permanent.get("units", []) as Array):
		if String((unit_value as Dictionary).get("id", "")) == "player":
			(unit_value as Dictionary)["jammed_until_end"] = true
	eq(CombatPreviewCore.forecast_repair_jam(permanent, "player").is_empty(), true, "клин до конца боя не чинится")


func test_action_availability_and_highlights_match_core() -> void:
	var player: Dictionary = _fighter(
		"player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 14, "wpn_pistol",
		{"firearms": 2, "throwing": 1, "explosives": 1}, [], {"agility": 2, "strength": 2}
	)
	player["grenades"] = 1
	var enemy: Dictionary = _fighter(
		"enemy_1", CombatCore.TEAM_ENEMY, Vector2i(5, 2), 6, "wpn_pistol",
		{"firearms": 1}, [], {"agility": 2, "strength": 2}
	)
	var half_state: Dictionary = _state([player, enemy], [{"cell": Vector2i(3, 2), "cover": CombatCore.COVER_HALF}])
	var availability: Dictionary = CombatPreviewCore.action_availability(half_state, "player")
	eq(availability.get("move", false), true, "доступно движение")
	eq(availability.get("attack", false), true, "доступна атака")
	eq(availability.get("aimed", false), true, "доступен прицельный выстрел")
	eq(availability.get("grenade", false), true, "доступна граната")
	eq(availability.get("push", false), false, "толчок вдали недоступен")
	eq(availability.get("repair", false), false, "починка без клина недоступна")
	eq(availability.get("end_turn", false), true, "конец хода доступен")
	var enemy_availability: Dictionary = CombatPreviewCore.action_availability(half_state, "enemy_1")
	for key in enemy_availability.keys():
		eq(enemy_availability[key], false, "неактивный юнит не действует: %s" % String(key))

	var zero_ap_state: Dictionary = half_state.duplicate(true)
	for unit_value in (zero_ap_state.get("units", []) as Array):
		if String((unit_value as Dictionary).get("id", "")) == "player":
			(unit_value as Dictionary)["ap"] = 0
	var no_ap: Dictionary = CombatPreviewCore.action_availability(zero_ap_state, "player")
	eq(no_ap.get("move", true), false, "без AP движение недоступно")
	eq(no_ap.get("attack", true), false, "без AP атака недоступна")
	eq(no_ap.get("end_turn", false), true, "конец хода доступен без AP")

	var terminal_state: Dictionary = half_state.duplicate(true)
	for unit_value in (terminal_state.get("units", []) as Array):
		if String((unit_value as Dictionary).get("id", "")) == "enemy_1":
			(unit_value as Dictionary)["hp"] = 0
	terminal_state = CombatCore.refresh_status(terminal_state)
	var terminal_availability: Dictionary = CombatPreviewCore.action_availability(terminal_state, "player")
	for key in terminal_availability.keys():
		eq(terminal_availability[key], false, "в терминальном статусе недоступно: %s" % String(key))

	var snapshot: Dictionary = half_state.duplicate(true)
	var highlights: Dictionary = CombatPreviewCore.highlights(half_state, "player", Vector2i(5, 2))
	eq(highlights.get("line", null), CombatCore.line_cells(Vector2i(2, 2), Vector2i(5, 2)), "линия видимости из ядра")
	eq(highlights.get("los", false), true, "LOS через half открыт")
	eq(int(highlights.get("cover_bonus", 0)), 2, "бонус укрытия цели")
	eq(highlights.get("target_half", null), [Vector2i(3, 2)] as Array[Vector2i], "half-клетка цели")
	eq(highlights.get("target_full", null), [] as Array[Vector2i], "full-клеток цели нет")
	eq(highlights.get("self_half", null), [Vector2i(3, 2)] as Array[Vector2i], "half-клетка своя")
	eq(highlights.get("self_full", null), [] as Array[Vector2i], "full-клеток своих нет")
	eq(half_state, snapshot, "подсветка не мутирует состояние")

	var full_state: Dictionary = _state([player, enemy], [{"cell": Vector2i(3, 2), "cover": CombatCore.COVER_FULL}])
	var blocked: Dictionary = CombatPreviewCore.highlights(full_state, "player", Vector2i(5, 2))
	eq(blocked.get("los", true), false, "full блокирует LOS")
	eq(int(blocked.get("cover_bonus", -1)), 0, "full не даёт бонуса +2")
	eq(blocked.get("target_full", null), [Vector2i(3, 2)] as Array[Vector2i], "full-клетка цели")
	eq(blocked.get("target_half", null), [] as Array[Vector2i], "half-клеток цели нет")
	eq(blocked.get("self_full", null), [Vector2i(3, 2)] as Array[Vector2i], "full-клетка своя")
	var empty_highlights: Dictionary = CombatPreviewCore.highlights(full_state, "missing", Vector2i(5, 2))
	eq(empty_highlights.get("line", [Vector2i.ZERO]), [] as Array[Vector2i], "неизвестный юнит — пустая подсветка")
	eq(GridCore.in_bounds(Vector2i(5, 2)), true, "клетка цели в сетке")
