extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CombatAI := preload("res://scripts/core/combat_ai.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const SkillCore := preload("res://scripts/core/skill_check.gd")
const GameScript := preload("res://scripts/autoload/game.gd")
const WEAPONS_DIR := "res://data/weapons"
const PERKS_DIR := "res://data/perks"

var _perks_cache: Dictionary = {}
var _weapons_cache: Dictionary = {}


func _unit(unit_id: String, team: String, cell: Vector2i, hp: int = 10) -> Dictionary:
	return {
		"id": unit_id,
		"team": team,
		"cell": cell,
		"hp": hp,
		"max_hp": hp,
	}


func _enemy(
	unit_id: String,
	cell: Vector2i,
	hp: int,
	weapon_id: String,
	skills: Dictionary = {},
	perks: Array = []
) -> Dictionary:
	var unit: Dictionary = _unit(unit_id, CombatCore.TEAM_ENEMY, cell, hp)
	unit["weapon_id"] = weapon_id
	unit["skills"] = skills.duplicate(true)
	unit["perks"] = perks.duplicate()
	return unit


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


func _perks() -> Dictionary:
	if _perks_cache.is_empty():
		for perk_id in CharacterCore.PERK_IDS:
			var data: Dictionary = _load_json("%s/%s.json" % [PERKS_DIR, perk_id])
			if not data.is_empty():
				_perks_cache[perk_id] = data
	return _perks_cache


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
				var weapon_id: String = String(data.get("id", file_name.get_basename()))
				_weapons_cache[weapon_id] = data
	return _weapons_cache


func _catalog() -> Dictionary:
	return {"weapons": _weapons().duplicate(true), "perks": _perks().duplicate(true)}


## Фиксированная очередь d20 через CharacterRules/SkillCheck.
func _checker_for_dice(dice: Array) -> Callable:
	var box: Dictionary = {"dice": dice.duplicate(), "calls": 0}
	var perks: Dictionary = _perks().duplicate(true)
	return func(
		actor: Dictionary,
		primary: StringName,
		difficulty: int,
		secondary: StringName,
		extra_modifier: int
	) -> Dictionary:
		var queue: Array = box["dice"]
		var die: int = int(queue.pop_front()) if not queue.is_empty() else 10
		box["calls"] = int(box["calls"]) + 1
		var primary_value: int = CharacterCore.actor_value(actor, primary)
		var secondary_value: int = 0
		if secondary != &"":
			secondary_value = CharacterCore.actor_value(actor, secondary)
		var profile: Dictionary = CharacterCore.build_check_profile(
			actor, primary, secondary, extra_modifier, perks
		)
		var result: Dictionary = SkillCore.resolve(
			die,
			primary_value,
			secondary_value,
			difficulty,
			int(profile.get("modifier", 0)),
			int(profile.get("crit_fail_max", 1))
		)
		result["primary"] = primary
		result["secondary"] = secondary
		return result


func _start_enemy_turn(player: Dictionary, enemies: Array, obstacles: Array = []) -> Dictionary:
	var units: Array = [player]
	units.append_array(enemies)
	var state: Dictionary = CombatCore.create_state(units, obstacles, _catalog())
	var guard: int = 0
	while guard < 16:
		var active: Dictionary = CombatCore.active_unit(state)
		if not active.is_empty() and String(active.get("team", "")) == CombatCore.TEAM_ENEMY:
			break
		state = CombatCore.end_turn(state)
		guard += 1
	return state


func _log_entries(state: Dictionary, entry_type: String = "") -> Array:
	var result: Array = []
	for entry_value in (state.get("log", []) as Array):
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		if entry_type.is_empty() or String(entry.get("type", "")) == entry_type:
			result.append(entry)
	return result


func _last_log(state: Dictionary) -> Dictionary:
	var entries: Array = _log_entries(state)
	return entries[entries.size() - 1] if not entries.is_empty() else {}


func _action_entries(state: Dictionary) -> Array:
	var result: Array = []
	for entry_value in _log_entries(state):
		var entry: Dictionary = entry_value
		if String(entry.get("type", "")) != "end_turn":
			result.append(entry)
	return result


## Seed, при котором первый randi_range(0, 3) равен direction_index.
func _seed_for_scatter(direction_index: int) -> int:
	for seed_value in range(1, 5000):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		if rng.randi_range(0, 3) == direction_index:
			return seed_value
	expect(false, "не найден seed для разброса %d" % direction_index)
	return 1


## Seed, при котором d20 из Game.rng даёт die, а следующий разброс — direction_index.
func _seed_for_grenade_failure(die: int, direction_index: int) -> int:
	for seed_value in range(1, 50000):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		if rng.randi_range(1, 20) != die:
			continue
		if rng.randi_range(0, 3) == direction_index:
			return seed_value
	expect(false, "не найден seed для броска %d и разброса %d" % [die, direction_index])
	return 1


func test_ai_take_turn_rejects_non_active_non_enemy_and_terminal_states() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 20)
	var enemy: Dictionary = _enemy("enemy_1", Vector2i(8, 8), 6, "wpn_pistol")
	var state: Dictionary = CombatCore.create_state([player, enemy], [], _catalog())
	var before: Dictionary = state.duplicate(true)
	var check: Callable = _checker_for_dice([10, 10])

	eq(
		CombatAI.take_turn(state, "enemy_1", check),
		state,
		"не в свой ход ИИ ничего не делает"
	)
	eq(
		CombatAI.take_turn(state, "player", check),
		state,
		"ИИ не управляет игроком"
	)
	eq(CombatAI.take_turn(state, "missing", check), state, "неизвестный юнит — no-op")
	eq(state, before, "входное состояние не мутировано")

	var victory_state: Dictionary = state.duplicate(true)
	(victory_state["units"] as Array)[1]["hp"] = 0
	victory_state = CombatCore.refresh_status(victory_state)
	eq(
		CombatAI.take_turn(victory_state, "enemy_1", check),
		victory_state,
		"в терминальном статусе ИИ — no-op"
	)


func test_ai_enemy_shoots_twice_from_los_and_ends_turn() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(2, 2), 20)
	var enemy: Dictionary = _enemy("enemy_1", Vector2i(5, 2), 10, "wpn_pistol")
	var state: Dictionary = _start_enemy_turn(player, [enemy])
	var before: Dictionary = state.duplicate(true)
	var result: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([12, 12]))

	eq(state, before, "исходное состояние не мутировано")
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 14, "два попадания пистолета: 20 − 6")
	eq(CombatCore.get_unit(result, "enemy_1").get("ap", -1), 0, "AP врага израсходованы")
	eq(_log_entries(result, "shot").size(), 2, "два выстрела в журнале")
	for entry_value in _log_entries(result, "shot"):
		var entry: Dictionary = entry_value
		eq(entry.get("attacker_id", ""), "enemy_1", "стреляет активный враг")
		eq(entry.get("target_id", ""), "player", "цель — игрок")
		eq(entry.get("outcome", -1), SkillCore.Outcome.SUCCESS, "успешный выстрел")
	eq(result.get("active_unit_id", ""), "player", "после хода врага активен игрок")
	eq(result.get("round", 0), 2, "единственный враг завершает раунд")
	eq(CombatCore.get_unit(result, "player").get("ap", -1), 2, "игрок начал новый ход с 2 AP")


func test_ai_prefers_target_without_cover() -> void:
	var covered: Dictionary = _unit("player_a", CombatCore.TEAM_PLAYER, Vector2i(6, 2), 10)
	var open: Dictionary = _unit("player_b", CombatCore.TEAM_PLAYER, Vector2i(3, 5), 12)
	var enemy: Dictionary = _enemy("enemy_1", Vector2i(3, 2), 10, "wpn_pistol")
	var state: Dictionary = _start_enemy_turn(
		covered, [open, enemy], [{"cell": Vector2i(4, 2), "cover": CombatCore.COVER_HALF}]
	)
	eq(CombatCore.cover_bonus(state, Vector2i(3, 2), Vector2i(6, 2)), 2, "у player_a есть half-укрытие")
	eq(CombatCore.cover_bonus(state, Vector2i(3, 2), Vector2i(3, 5)), 0, "у player_b нет укрытия")

	var result: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([12, 12]))
	var shots: Array = _log_entries(result, "shot")
	eq(shots.size(), 2, "враг стреляет дважды")
	eq((shots[0] as Dictionary).get("target_id", ""), "player_b", "цель без укрытия приоритетнее")
	eq(CombatCore.get_unit(result, "player_b").get("hp", -1), 6, "player_b получил два попадания")
	eq(CombatCore.get_unit(result, "player_a").get("hp", -1), 10, "player_a в укрытии не задет")


func test_ai_moves_around_wall_into_los_and_shoots() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(7, 5), 20)
	var enemy: Dictionary = _enemy("enemy_1", Vector2i(1, 5), 10, "wpn_pistol")
	var state: Dictionary = _start_enemy_turn(
		player, [enemy], [{"cell": Vector2i(4, 5), "cover": CombatCore.COVER_FULL}]
	)
	eq(CombatCore.has_los(state, Vector2i(1, 5), Vector2i(7, 5)), false, "стена перекрывает LOS")
	eq(CombatCore.can_shoot(state, "enemy_1", "player", false), false, "без LOS стрелять нельзя")

	var result: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([12]))
	var moves: Array = _log_entries(result, "move")
	var shots: Array = _log_entries(result, "shot")
	eq(moves.size(), 1, "сначала перемещение")
	eq(shots.size(), 1, "после обхода стены — выстрел")
	var moved_to: Vector2i = (moves[0] as Dictionary).get("to", GridCore.INVALID_CELL)
	expect(
		CombatCore.has_los(result, moved_to, Vector2i(7, 5)),
		"новая клетка открывает LOS"
	)
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 17, "выстрел после движения попал")
	eq(CombatCore.get_unit(result, "enemy_1").get("ap", -1), 0, "ход потратил оба AP")


func test_ai_moves_into_range_and_prefers_half_cover_cell() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(8, 5), 20)
	var enemy: Dictionary = _enemy("enemy_1", Vector2i(1, 5), 10, "wpn_pistol")
	var state: Dictionary = _start_enemy_turn(
		player, [enemy], [{"cell": Vector2i(6, 5), "cover": CombatCore.COVER_HALF}]
	)
	var result: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([12]))
	eq(
		CombatCore.get_unit(result, "enemy_1").get("cell", GridCore.INVALID_CELL),
		Vector2i(5, 5),
		"враг занял клетку в дальности и за half-укрытием"
	)
	var entries: Array = _action_entries(result)
	eq(entries.size(), 2, "ход состоит из движения и выстрела")
	eq(String((entries[0] as Dictionary).get("type", "")), "move", "сначала движение")
	eq(String((entries[1] as Dictionary).get("type", "")), "shot", "затем выстрел")
	var shot: Dictionary = entries[1]
	eq(shot.get("difficulty", 0), 12, "half-укрытие подняло сложность выстрела до 12")
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 17, "выстрел на 12 попал")


func test_ai_melee_in_contact_when_not_ranged_specialist() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(5, 5), 20)
	var enemy: Dictionary = _enemy(
		"enemy_1", Vector2i(6, 5), 10, "wpn_pistol", {"firearms": 0, "melee": 2}
	)
	var state: Dictionary = _start_enemy_turn(player, [enemy])
	eq(CombatCore.is_engaged(state, "enemy_1"), true, "враг в контакте")

	var result: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([10, 10]))
	eq(_log_entries(result, "melee").size(), 2, "в контакте враг бьёт дважды")
	eq(_log_entries(result, "shot").size(), 0, "стрелять в контакте нельзя")
	eq(_log_entries(result, "push").size(), 0, "без преимущества firearms толчок не нужен")
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 14, "два удара по 3 урона")
	eq(CombatCore.get_unit(result, "enemy_1").get("ap", -1), 0, "AP потрачены")
	eq(result.get("active_unit_id", ""), "player", "ход передан игроку")


func test_ai_push_then_shoot_and_push_failure_falls_back_to_melee() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(6, 5), 20)
	var enemy: Dictionary = _enemy(
		"enemy_1", Vector2i(5, 5), 10, "wpn_pistol", {"firearms": 3, "melee": 0}
	)
	var state: Dictionary = _start_enemy_turn(player, [enemy])

	var pushed: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([10, 12]))
	eq(_log_entries(pushed, "push").size(), 1, "сначала толчок")
	eq(_log_entries(pushed, "shot").size(), 1, "после толчка — выстрел")
	eq(
		CombatCore.get_unit(pushed, "player").get("cell", GridCore.INVALID_CELL),
		Vector2i(7, 5),
		"успешный толчок отодвинул игрока"
	)
	eq(CombatCore.get_unit(pushed, "player").get("hp", -1), 17, "выстрел после толчка попал")
	eq(CombatCore.get_unit(pushed, "enemy_1").get("ap", -1), 0, "толчок и выстрел стоят 2 AP")

	var failed: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([1, 10]))
	var push_entry: Dictionary = (_log_entries(failed, "push") as Array)[0]
	eq(push_entry.get("success", true), false, "толчок провален")
	eq(_log_entries(failed, "melee").size(), 1, "после провала толчка — ближний бой")
	eq(_log_entries(failed, "shot").size(), 0, "выстрела нет")
	eq(
		CombatCore.get_unit(failed, "player").get("cell", GridCore.INVALID_CELL),
		Vector2i(6, 5),
		"цель осталась на месте"
	)
	eq(CombatCore.get_unit(failed, "player").get("hp", -1), 17, "ближний удар нанёс урон")


func test_ai_throws_grenade_and_avoids_friendly_fire() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(8, 5), 20)
	var thrower: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "wpn_pistol")
	thrower["grenades"] = 1
	var state: Dictionary = _start_enemy_turn(player, [thrower])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _seed_for_scatter(0)

	var result: Dictionary = CombatAI.take_turn(
		state, "enemy_1", _checker_for_dice([5]), rng
	)
	var grenade_entries: Array = _log_entries(result, "grenade")
	eq(grenade_entries.size(), 1, "враг бросил гранату")
	var entry: Dictionary = grenade_entries[0]
	eq(entry.get("target_cell", GridCore.INVALID_CELL), Vector2i(8, 5), "цель — клетка игрока")
	eq(entry.get("outcome", -1), SkillCore.Outcome.FAILURE, "провал броска")
	eq(entry.get("center", GridCore.INVALID_CELL), Vector2i(8, 4), "разброс на север из RNG")
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 17, "игроку досталось половина урона")
	eq(CombatCore.get_unit(result, "enemy_1").get("grenades", -1), 0, "граната израсходована")
	eq(CombatCore.get_unit(result, "enemy_1").get("ap", -1), 0, "граната стоит 2 AP")
	eq(result.get("active_unit_id", ""), "player", "ход передан игроку")

	# Свой союзник в зоне взрыва: гранату не бросаем, переходим к стрельбе.
	var ally: Dictionary = _enemy("enemy_2", Vector2i(8, 6), 6, "")
	var guarded_player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(8, 5), 20)
	var second_thrower: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "wpn_pistol")
	second_thrower["grenades"] = 1
	var guarded: Dictionary = _start_enemy_turn(guarded_player, [second_thrower, ally])
	var no_grenade: Dictionary = CombatAI.take_turn(
		guarded, "enemy_1", _checker_for_dice([12, 12])
	)
	eq(_log_entries(no_grenade, "grenade").size(), 0, "граната не бросается по своим")
	eq(_log_entries(no_grenade, "shot").size(), 2, "вместо гранаты — два выстрела")
	eq(CombatCore.get_unit(no_grenade, "enemy_1").get("grenades", 0), 1, "запас гранат цел")
	eq(CombatCore.get_unit(no_grenade, "player").get("hp", -1), 14, "оба выстрела попали")


func test_ai_repairs_jam_then_shoots_and_handles_bad_checks() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(8, 5), 20)
	var enemy: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "wpn_pistol")
	enemy["jammed"] = true
	var state: Dictionary = _start_enemy_turn(player, [enemy])
	var result: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([12, 12]))
	var entries: Array = _action_entries(result)
	eq(_log_entries(result, "repair_jam").size(), 1, "заклиненный враг чинит оружие")
	eq(entries.size(), 2, "ход состоит из починки и выстрела")
	eq(String((entries[0] as Dictionary).get("type", "")), "repair_jam", "сначала починка")
	eq(String((entries[1] as Dictionary).get("type", "")), "shot", "после починки стреляет")
	eq(CombatCore.get_unit(result, "enemy_1").get("jammed", true), false, "клин снят")
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 17, "выстрел после починки попал")

	# Битый чекер: действие не меняет состояние — ИИ не зацикливается и завершает ход.
	var malformed: Callable = func(
		_actor: Dictionary,
		_primary: StringName,
		_difficulty: int,
		_secondary: StringName,
		_extra_modifier: int
	) -> Dictionary:
		return {}
	var fresh_enemy: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "wpn_pistol")
	var fresh: Dictionary = _start_enemy_turn(player, [fresh_enemy])
	var malformed_result: Dictionary = CombatAI.take_turn(fresh, "enemy_1", malformed)
	eq(malformed_result.get("active_unit_id", ""), "player", "битый чекер не мешает концу хода")
	eq(_log_entries(malformed_result, "shot").size(), 0, "битый чекер не пишет выстрел")
	eq(_log_entries(malformed_result, "end_turn").size(), 2, "ход завершён штатно")

	# Без check_fn ИИ не действует и просто завершает ход.
	var no_check_result: Dictionary = CombatAI.take_turn(fresh, "enemy_1")
	eq(no_check_result.get("active_unit_id", ""), "player", "без check_fn ход завершается")
	eq(_log_entries(no_check_result, "shot").size(), 0, "без check_fn выстрелов нет")

	# Без rng граната недоступна; враг без оружия всё равно завершает ход.
	var unarmed: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "")
	unarmed["grenades"] = 1
	var unarmed_state: Dictionary = _start_enemy_turn(player, [unarmed])
	var unarmed_result: Dictionary = CombatAI.take_turn(
		unarmed_state, "enemy_1", _checker_for_dice([10, 10])
	)
	eq(_log_entries(unarmed_result, "grenade").size(), 0, "без rng граната не бросается")
	eq(unarmed_result.get("active_unit_id", ""), "player", "ход без rng завершается")


func test_ai_ends_turn_to_next_enemy_and_is_deterministic_with_game_rng() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(8, 5), 20)
	var first: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "wpn_pistol")
	var second: Dictionary = _enemy("enemy_2", Vector2i(9, 9), 8, "")
	var state: Dictionary = _start_enemy_turn(player, [first, second])
	var first_result: Dictionary = CombatAI.take_turn(state, "enemy_1", _checker_for_dice([12, 12]))
	eq(first_result.get("active_unit_id", ""), "enemy_2", "после enemy_1 ход у enemy_2")
	eq(first_result.get("round", 0), 1, "раунд ещё первый")
	eq(CombatCore.get_unit(first_result, "enemy_2").get("ap", -1), 2, "enemy_2 получил 2 AP")
	eq(CombatCore.get_unit(first_result, "enemy_1").get("ap", -1), 0, "AP enemy_1 сгорели")

	# Одинаковый seed и состояние дают одинаковый ход через Game.check/Game.rng.
	var seed_value: int = _seed_for_grenade_failure(5, 0)
	var grenadier: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "wpn_pistol")
	grenadier["grenades"] = 1
	var initial: Dictionary = _start_enemy_turn(player, [grenadier])
	var game_one: Variant = GameScript.new()
	var game_two: Variant = GameScript.new()
	game_one.start_run(seed_value)
	game_two.start_run(seed_value)
	var run_one: Dictionary = CombatAI.take_turn(
		initial, "enemy_1", Callable(game_one, "check"), game_one.get("rng")
	)
	var run_two: Dictionary = CombatAI.take_turn(
		initial, "enemy_1", Callable(game_two, "check"), game_two.get("rng")
	)
	eq(run_one, run_two, "одинаковый seed — одинаковый ход")
	eq(_log_entries(run_one, "grenade").size(), 1, "через Game.check брошена граната")
	eq(_last_log(run_one).get("type", ""), "end_turn", "последняя запись — конец хода")
	eq(
		CombatCore.get_unit(run_one, "player").get("hp", -1),
		17,
		"разброс на соседнюю клетку задел игрока половиной урона"
	)
	game_one.free()
	game_two.free()


func test_ai_without_actions_terminates_turn_without_looping() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(5, 5), 20)
	var boxed: Dictionary = _enemy("enemy_1", Vector2i(0, 0), 10, "")
	var obstacles: Array = [
		{"cell": Vector2i(1, 0), "cover": CombatCore.COVER_FULL},
		{"cell": Vector2i(0, 1), "cover": CombatCore.COVER_FULL},
	]
	var state: Dictionary = _start_enemy_turn(player, [boxed], obstacles)
	eq(CombatCore.get_unit(state, "enemy_1").get("ap", 0), 2, "заблокированный враг начал ход")
	var check_box: Dictionary = {"calls": 0}
	var counting_check: Callable = func(
		_actor: Dictionary,
		_primary: StringName,
		_difficulty: int,
		_secondary: StringName,
		_extra_modifier: int
	) -> Dictionary:
		check_box["calls"] = int(check_box["calls"]) + 1
		return {}
	var result: Dictionary = CombatAI.take_turn(state, "enemy_1", counting_check)
	eq(_action_entries(result).size(), 0, "без доступных действий журнал не пополняется")
	eq(int(check_box["calls"]), 0, "недоступные действия не вызывают проверку")
	eq(result.get("active_unit_id", ""), "player", "ход врага всё равно завершён")
	eq(result.get("round", 0), 2, "бой перешёл к следующему раунду")
	eq(CombatCore.get_unit(result, "enemy_1").get("ap", -1), 0, "AP врага сброшены")


func test_ai_grenade_avoids_friendly_fire_from_scatter() -> void:
	var player: Dictionary = _unit("player", CombatCore.TEAM_PLAYER, Vector2i(8, 5), 20)
	var ally: Dictionary = _enemy("enemy_2", Vector2i(8, 3), 8, "")
	var thrower: Dictionary = _enemy("enemy_1", Vector2i(5, 5), 10, "wpn_pistol")
	thrower["grenades"] = 1
	var state: Dictionary = _start_enemy_turn(player, [thrower, ally])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _seed_for_scatter(0)

	# Прямая клетка игрока опасна: разброс на север задел бы союзника (8,3).
	var result: Dictionary = CombatAI.take_turn(
		state, "enemy_1", _checker_for_dice([5]), rng
	)
	var entries: Array = _log_entries(result, "grenade")
	eq(entries.size(), 1, "враг бросает гранату с безопасной клетки")
	var entry: Dictionary = entries[0]
	eq(
		entry.get("target_cell", GridCore.INVALID_CELL),
		Vector2i(8, 6),
		"цель выбрана с учётом разброса и союзника рядом"
	)
	eq(entry.get("outcome", -1), SkillCore.Outcome.FAILURE, "бросок провален")
	eq(
		entry.get("center", GridCore.INVALID_CELL),
		Vector2i(8, 6),
		"разброс на север заблокирован игроком — граната осталась в цели"
	)
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 17, "игрок задет половиной урона")
	eq(CombatCore.get_unit(result, "enemy_2").get("hp", -1), 8, "союзник не задет разбросом")
	eq(CombatCore.get_unit(result, "enemy_1").get("hp", -1), 10, "бросавший не задел себя")
	eq(result.get("active_unit_id", ""), "enemy_2", "ход передан следующему врагу")
