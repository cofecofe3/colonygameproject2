extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const DialogueCore := preload("res://scripts/core/dialogue_rules.gd")
const SkillCore := preload("res://scripts/core/skill_check.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")


func _loc() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Loc")


func _t(key: StringName, args: Array = []) -> String:
	return String(_loc().call("t", key, args))


func _outcome(outcome: int) -> String:
	return _t(StringName("check.outcome.%s" % DialogueCore.outcome_name(outcome)))


func _unit(unit_id: String, team: String, cell: Vector2i, weapon_id: String) -> Dictionary:
	return {
		"id": unit_id,
		"team": team,
		"cell": cell,
		"hp": 10,
		"max_hp": 10,
		"weapon_id": weapon_id,
		"skills": {},
		"attributes": {},
		"perks": [],
	}


func _state() -> Dictionary:
	var catalog: Dictionary = {
		"weapons": {
			"wpn_pistol": {"id": "wpn_pistol", "damage": 3, "range": 5},
			"wpn_carbine": {"id": "wpn_carbine", "damage": 4, "range": 7},
		},
		"perks": {},
	}
	return CombatCore.create_state(
		[
			_unit("player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), "wpn_pistol"),
			_unit("enemy_1", CombatCore.TEAM_ENEMY, Vector2i(5, 2), "wpn_carbine"),
		],
		[],
		catalog
	)


func test_battle_text_names_and_action_labels() -> void:
	var state: Dictionary = _state()
	eq(BattleText.unit_name(state, "player"), _t(&"ui.battle.unit.player"), "имя игрока")
	eq(BattleText.unit_name(state, "enemy_1"), _t(&"ui.battle.unit.enemy_id", ["enemy_1"]), "имя врага с id")
	eq(BattleText.unit_name(state, "missing"), "missing", "неизвестный юнит — id")
	eq(
		BattleText.status_unit_name(CombatCore.get_unit(state, "player")),
		_t(&"ui.battle.unit.player"),
		"статус игрока"
	)
	eq(
		BattleText.status_unit_name(CombatCore.get_unit(state, "enemy_1")),
		_t(&"ui.battle.unit.enemy"),
		"статус врага"
	)
	eq(BattleText.weapon_name(state, CombatCore.get_unit(state, "player")), _t(&"item.wpn_pistol.name"), "имя пистолета")
	eq(BattleText.weapon_name(state, CombatCore.get_unit(state, "enemy_1")), _t(&"item.wpn_carbine.name"), "имя карабина")
	eq(BattleText.weapon_name(state, {"weapon_id": "wpn_unknown"}), _t(&"ui.battle.weapon.none"), "неизвестное оружие — заглушка")
	eq(BattleText.weapon_name(state, {"weapon_id": ""}), _t(&"ui.battle.weapon.none"), "без оружия — заглушка")
	eq(BattleText.jam_name({}), _t(&"ui.battle.jam.ready"), "клин: готово")
	eq(BattleText.jam_name({"jammed": true}), _t(&"ui.battle.jam.jammed"), "клин: заклинено")
	eq(
		BattleText.jam_name({"jammed": true, "jammed_until_end": true}),
		_t(&"ui.battle.jam.jammed_until_end"),
		"клин до конца боя"
	)
	eq(BattleText.stat_name("firearms"), _t(&"ui.skill.firearms"), "навык по ключу")
	eq(BattleText.stat_name("strength"), _t(&"ui.attribute.strength"), "характеристика по ключу")
	eq(BattleText.stat_name(""), "", "пустой показатель")
	eq(BattleText.stat_name("unknown"), "unknown", "неизвестный показатель")
	eq(BattleText.outcome_text(SkillCore.Outcome.CRITICAL_FAILURE), _outcome(SkillCore.Outcome.CRITICAL_FAILURE), "текст крит. провала")
	eq(BattleText.outcome_text(SkillCore.Outcome.FAILURE), _outcome(SkillCore.Outcome.FAILURE), "текст провала")
	eq(BattleText.outcome_text(SkillCore.Outcome.SUCCESS), _outcome(SkillCore.Outcome.SUCCESS), "текст успеха")
	eq(BattleText.outcome_text(SkillCore.Outcome.CRITICAL_SUCCESS), _outcome(SkillCore.Outcome.CRITICAL_SUCCESS), "текст крит. успеха")
	var action_expected: Dictionary = {
		"move": &"ui.battle.action.move",
		"attack": &"ui.battle.action.attack",
		"shot": &"ui.battle.action.attack",
		"melee": &"ui.battle.action.attack",
		"aimed": &"ui.battle.action.aimed",
		"aimed_shot": &"ui.battle.action.aimed",
		"push": &"ui.battle.action.push",
		"grenade": &"ui.battle.action.grenade",
		"repair": &"ui.battle.action.repair",
		"repair_jam": &"ui.battle.action.repair",
	}
	for action_id in action_expected.keys():
		eq(BattleText.action_name(String(action_id)), _t(action_expected[action_id]), "название действия %s" % String(action_id))
	eq(BattleText.action_name("unknown"), "unknown", "неизвестное действие — id")


func test_battle_text_format_forecast_localized_without_placeholders() -> void:
	var state: Dictionary = _state()
	eq(BattleText.format_forecast(state, {}), _t(&"ui.battle.forecast.none"), "пустой прогноз")

	var aimed: Dictionary = {
		"action": "aimed_shot",
		"primary": "firearms",
		"secondary": "",
		"difficulty": 12,
		"modifier": -1,
		"success_percent": 40,
		"critical_success_percent": 10,
		"critical_failure_percent": 5,
		"ap_cost": 2,
		"damage_success": 5,
		"damage_crit": 10,
		"jams_on_critical_failure": true,
	}
	var aimed_text: String = BattleText.format_forecast(state, aimed)
	expect(aimed_text.contains(_t(&"ui.battle.forecast.heading", [_t(&"ui.battle.action.aimed")])), "заголовок прицельного")
	expect(aimed_text.contains(_t(&"ui.battle.forecast.skill", [_t(&"ui.skill.firearms")])), "проверка прицельного")
	expect(aimed_text.contains(_t(&"ui.battle.forecast.difficulty", [12])), "сложность прицельного")
	expect(aimed_text.contains(_t(&"ui.battle.forecast.modifier", [-1])), "модификатор прицельного")
	expect(aimed_text.contains(_t(&"ui.battle.forecast.chances", [40, 10, 5])), "шансы прицельного")
	expect(aimed_text.contains(_t(&"ui.battle.forecast.ap", [2])), "AP прицельного")
	expect(aimed_text.contains(_t(&"ui.battle.forecast.damage", [5, 10])), "урон прицельного")
	expect(aimed_text.contains(_t(&"ui.battle.forecast.crit_fail_jam")), "клин при крит. провале")
	expect(aimed_text.find("%s") == -1 and aimed_text.find("%d") == -1, "в прогнозе прицельного нет плейсхолдеров")

	var grenade: Dictionary = {
		"action": "grenade",
		"primary": "throwing",
		"secondary": "explosives",
		"difficulty": 12,
		"modifier": 0,
		"success_percent": 35,
		"critical_success_percent": 5,
		"critical_failure_percent": 5,
		"ap_cost": 2,
		"full_damage": 7,
		"half_damage": 3,
		"scatter_cells": [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1)],
		"jams_on_critical_failure": false,
	}
	var grenade_text: String = BattleText.format_forecast(state, grenade)
	expect(grenade_text.contains(_t(&"ui.battle.forecast.heading", [_t(&"ui.battle.action.grenade")])), "заголовок гранаты")
	expect(grenade_text.contains(_t(&"ui.battle.forecast.skill_pair", [_t(&"ui.skill.throwing"), _t(&"ui.skill.explosives")])), "пара навыков гранаты")
	expect(grenade_text.contains(_t(&"ui.battle.forecast.grenade", [7, 3, 4])), "урон и разброс гранаты")
	expect(grenade_text.find(_t(&"ui.battle.forecast.crit_fail_jam")) == -1, "граната не клинит")
	expect(grenade_text.find("%s") == -1 and grenade_text.find("%d") == -1, "в прогнозе гранаты нет плейсхолдеров")

	var repair: Dictionary = {
		"action": "repair_jam",
		"primary": "mechanics",
		"secondary": "firearms",
		"difficulty": 12,
		"modifier": 0,
		"success_percent": 50,
		"critical_success_percent": 5,
		"critical_failure_percent": 10,
		"ap_cost": 1,
	}
	var repair_text: String = BattleText.format_forecast(state, repair)
	expect(repair_text.contains(_t(&"ui.battle.forecast.skill_pair", [_t(&"ui.skill.mechanics"), _t(&"ui.skill.firearms")])), "пара навыков починки")
	expect(repair_text.contains(_t(&"ui.battle.forecast.repair")), "эффект починки")
	expect(repair_text.find("%s") == -1 and repair_text.find("%d") == -1, "в прогнозе починки нет плейсхолдеров")

	var push: Dictionary = {
		"action": "push",
		"primary": "strength",
		"secondary": "",
		"difficulty": 12,
		"modifier": 0,
		"success_percent": 55,
		"critical_success_percent": 5,
		"critical_failure_percent": 5,
		"ap_cost": 1,
		"from_cell": Vector2i(3, 2),
		"to_cell": Vector2i(4, 2),
	}
	var push_text: String = BattleText.format_forecast(state, push)
	expect(push_text.contains(_t(&"ui.battle.forecast.skill", [_t(&"ui.attribute.strength")])), "проверка толчка")
	expect(push_text.contains(_t(&"ui.battle.forecast.push", [3, 2, 4, 2])), "сдвиг цели толчка")
	expect(push_text.find("%s") == -1 and push_text.find("%d") == -1, "в прогнозе толчка нет плейсхолдеров")

	var move: Dictionary = {
		"action": "move",
		"attacker_id": "player",
		"target_cell": Vector2i(3, 2),
		"ap_cost": 1,
		"path": [Vector2i(2, 2), Vector2i(3, 2)],
		"escapes": [
			{
				"action": "escape",
				"attacker_id": "enemy_1",
				"success_percent": 60,
				"damage": 1,
			},
		],
	}
	var move_text: String = BattleText.format_forecast(state, move)
	expect(move_text.contains(_t(&"ui.battle.action.move")), "заголовок перемещения")
	expect(move_text.contains(_t(&"ui.battle.forecast.move", [1, 2])), "стоимость и длина пути")
	expect(
		move_text.contains(_t(&"ui.battle.forecast.escape", [
			_t(&"ui.battle.unit.enemy_id", ["enemy_1"]), 60, 1,
		])),
		"предупреждение об автоатаке при побеге"
	)
	expect(move_text.find("%s") == -1 and move_text.find("%d") == -1, "в прогнозе перемещения нет плейсхолдеров")


func test_battle_text_format_log_entries_without_formulas() -> void:
	var state: Dictionary = _state()
	var player: String = _t(&"ui.battle.unit.player")
	var enemy: String = _t(&"ui.battle.unit.enemy_id", ["enemy_1"])
	eq(BattleText.format_log(state, []), _t(&"ui.battle.log.empty"), "пустой журнал")
	eq(BattleText.format_log(state, [{"type": "unknown"}]), _t(&"ui.battle.log.empty"), "неизвестные записи пропускаются")
	eq(BattleText.format_log_entry(state, {"type": "unknown"}), "", "неизвестный тип — пустая строка")

	var entries_and_expected: Array = []
	entries_and_expected.append([
		{"type": "move", "unit_id": "player"},
		_t(&"ui.battle.log.move", [player]),
	])
	entries_and_expected.append([
		{"type": "end_turn", "from_unit_id": "player", "to_unit_id": "enemy_1"},
		_t(&"ui.battle.log.end_turn", [player, enemy]),
	])
	entries_and_expected.append([
		{
			"type": "shot", "attacker_id": "player", "target_id": "enemy_1",
			"aimed": false, "jammed": false, "die": 12, "difficulty": 10,
			"outcome": SkillCore.Outcome.SUCCESS, "damage": 3,
		},
		_t(&"ui.battle.log.shot", [player, enemy, 12, 10, _outcome(SkillCore.Outcome.SUCCESS), 3]),
	])
	entries_and_expected.append([
		{
			"type": "shot", "attacker_id": "player", "target_id": "enemy_1",
			"aimed": false, "jammed": true, "die": 1, "difficulty": 10,
			"outcome": SkillCore.Outcome.CRITICAL_FAILURE, "damage": 0,
		},
		_t(&"ui.battle.log.shot_jammed", [
			player, enemy, 1, 10, _outcome(SkillCore.Outcome.CRITICAL_FAILURE), 0,
		]),
	])
	entries_and_expected.append([
		{
			"type": "shot", "attacker_id": "player", "target_id": "enemy_1",
			"aimed": true, "jammed": false, "die": 15, "difficulty": 12,
			"outcome": SkillCore.Outcome.SUCCESS, "damage": 5,
		},
		_t(&"ui.battle.log.aimed_shot", [player, enemy, 15, 12, _outcome(SkillCore.Outcome.SUCCESS), 5]),
	])
	entries_and_expected.append([
		{
			"type": "shot", "attacker_id": "player", "target_id": "enemy_1",
			"aimed": true, "jammed": true, "die": 1, "difficulty": 12,
			"outcome": SkillCore.Outcome.CRITICAL_FAILURE, "damage": 0,
		},
		_t(&"ui.battle.log.aimed_shot_jammed", [
			player, enemy, 1, 12, _outcome(SkillCore.Outcome.CRITICAL_FAILURE), 0,
		]),
	])
	entries_and_expected.append([
		{
			"type": "melee", "attacker_id": "player", "target_id": "enemy_1",
			"die": 14, "difficulty": 10, "outcome": SkillCore.Outcome.SUCCESS, "damage": 4,
		},
		_t(&"ui.battle.log.melee", [player, enemy, 14, 10, _outcome(SkillCore.Outcome.SUCCESS), 4]),
	])
	entries_and_expected.append([
		{
			"type": "push", "attacker_id": "player", "target_id": "enemy_1",
			"die": 17, "difficulty": 12, "outcome": SkillCore.Outcome.CRITICAL_SUCCESS,
			"success": true,
		},
		_t(&"ui.battle.log.push_success", [
			player, enemy, 17, 12, _outcome(SkillCore.Outcome.CRITICAL_SUCCESS),
		]),
	])
	entries_and_expected.append([
		{
			"type": "push", "attacker_id": "player", "target_id": "enemy_1",
			"die": 3, "difficulty": 12, "outcome": SkillCore.Outcome.FAILURE,
			"success": false,
		},
		_t(&"ui.battle.log.push_fail", [player, enemy, 3, 12, _outcome(SkillCore.Outcome.FAILURE)]),
	])
	entries_and_expected.append([
		{
			"type": "auto_attack", "attacker_id": "enemy_1", "target_id": "player",
			"die": 11, "difficulty": 12, "outcome": SkillCore.Outcome.SUCCESS, "dodged": true,
			"damage": 0,
		},
		_t(&"ui.battle.log.auto_attack_dodged", [
			enemy, player, 11, 12, _outcome(SkillCore.Outcome.SUCCESS),
		]),
	])
	entries_and_expected.append([
		{
			"type": "auto_attack", "attacker_id": "enemy_1", "target_id": "player",
			"die": 4, "difficulty": 12, "outcome": SkillCore.Outcome.FAILURE, "dodged": false,
			"damage": 1,
		},
		_t(&"ui.battle.log.auto_attack_hit", [
			enemy, player, 4, 12, _outcome(SkillCore.Outcome.FAILURE), 1,
		]),
	])
	entries_and_expected.append([
		{
			"type": "repair_jam", "unit_id": "player", "die": 1, "difficulty": 12,
			"outcome": SkillCore.Outcome.CRITICAL_FAILURE, "repaired": false,
			"jammed_until_end": true, "ap_restored": 0,
		},
		_t(&"ui.battle.log.repair_jammed", [
			player, 1, 12, _outcome(SkillCore.Outcome.CRITICAL_FAILURE),
		]),
	])
	entries_and_expected.append([
		{
			"type": "repair_jam", "unit_id": "player", "die": 20, "difficulty": 12,
			"outcome": SkillCore.Outcome.CRITICAL_SUCCESS, "repaired": true,
			"jammed_until_end": false, "ap_restored": 1,
		},
		_t(&"ui.battle.log.repair_repaired_crit", [
			player, 20, 12, _outcome(SkillCore.Outcome.CRITICAL_SUCCESS),
		]),
	])
	entries_and_expected.append([
		{
			"type": "repair_jam", "unit_id": "player", "die": 15, "difficulty": 12,
			"outcome": SkillCore.Outcome.SUCCESS, "repaired": true,
			"jammed_until_end": false, "ap_restored": 0,
		},
		_t(&"ui.battle.log.repair_repaired", [
			player, 15, 12, _outcome(SkillCore.Outcome.SUCCESS),
		]),
	])
	entries_and_expected.append([
		{
			"type": "repair_jam", "unit_id": "player", "die": 5, "difficulty": 12,
			"outcome": SkillCore.Outcome.FAILURE, "repaired": false,
			"jammed_until_end": false, "ap_restored": 0,
		},
		_t(&"ui.battle.log.repair_failed", [player, 5, 12, _outcome(SkillCore.Outcome.FAILURE)]),
	])
	entries_and_expected.append([
		{
			"type": "grenade", "attacker_id": "player", "die": 16, "difficulty": 12,
			"outcome": SkillCore.Outcome.SUCCESS, "scattered": false, "damage": 7,
		},
		_t(&"ui.battle.log.grenade", [
			player, 16, 12, _outcome(SkillCore.Outcome.SUCCESS), 7,
		]),
	])
	entries_and_expected.append([
		{
			"type": "grenade", "attacker_id": "player", "die": 8, "difficulty": 12,
			"outcome": SkillCore.Outcome.FAILURE, "scattered": true, "damage": 7,
		},
		_t(&"ui.battle.log.grenade_scattered", [
			player, 8, 12, _outcome(SkillCore.Outcome.FAILURE), 7,
		]),
	])
	for case_value in entries_and_expected:
		var case_data: Array = case_value
		var entry: Dictionary = case_data[0]
		var expected: String = case_data[1]
		var actual: String = BattleText.format_log_entry(state, entry)
		eq(actual, expected, "запись журнала %s" % String(entry.get("type", "")))
		expect(not actual.is_empty(), "запись журнала не пуста: %s" % String(entry.get("type", "")))
		expect(actual.find("%s") == -1 and actual.find("%d") == -1, "в журнале нет плейсхолдеров")
		expect(actual.find("=") == -1 and actual.find("d20") == -1, "в журнале нет формул")

	var joined: String = BattleText.format_log(state, [
		{"type": "move", "unit_id": "player"},
		{"type": "end_turn", "from_unit_id": "player", "to_unit_id": "enemy_1"},
	])
	eq(
		joined,
		_t(&"ui.battle.log.move", [player]) + "\n" + _t(&"ui.battle.log.end_turn", [player, enemy]),
		"записи журнала соединяются построчно"
	)
