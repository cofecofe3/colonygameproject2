extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")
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


func _fighter(
	unit_id: String,
	team: String,
	cell: Vector2i,
	hp: int,
	weapon_id: String,
	skills: Dictionary = {},
	perks: Array = []
) -> Dictionary:
	var unit: Dictionary = _unit(unit_id, team, cell, hp)
	unit["weapon_id"] = weapon_id
	unit["skills"] = skills.duplicate(true)
	unit["perks"] = perks.duplicate()
	return unit


func _ongoing_state() -> Dictionary:
	return CombatCore.create_state([
		_unit("enemy_2", "enemy", Vector2i(9, 9), 8),
		_unit("player", "player", Vector2i(5, 5), 14),
		_unit("enemy_1", "enemy", Vector2i(11, 1), 6),
	])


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


func _combat_state(
	player: Dictionary,
	enemy: Dictionary,
	obstacles: Array = []
) -> Dictionary:
	return CombatCore.create_state([player, enemy], obstacles, _catalog())


## Чистый чекер с фиксированной очередью d20: формула и перки через CharacterRules/SkillCheck.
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


func _counting_checker() -> Dictionary:
	var box: Dictionary = {"calls": 0}
	var fn: Callable = func(
		_actor: Dictionary,
		_primary: StringName,
		difficulty: int,
		_secondary: StringName,
		_extra_modifier: int
	) -> Dictionary:
		box["calls"] = int(box["calls"]) + 1
		return {
			"outcome": SkillCore.Outcome.SUCCESS,
			"die": 15,
			"total": 15,
			"difficulty": difficulty,
		}
	return {"fn": fn, "box": box}


func _last_log(state: Dictionary) -> Dictionary:
	var entries: Array = state.get("log", [])
	if entries.is_empty():
		return {}
	var last: Variant = entries[entries.size() - 1]
	return last if last is Dictionary else {}


func _seed_for_die(target: int) -> int:
	for seed_value in range(1, 5000):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		if rng.randi_range(1, 20) == target:
			return seed_value
	expect(false, "не найден seed для d20 = %d" % target)
	return 1


func test_initial_state_orders_player_first_and_enemies_by_id() -> void:
	var enemy: Dictionary = _unit("enemy_1", "enemy", Vector2i(9, 9), 6)
	var player: Dictionary = _unit("player", "player", Vector2i(5, 5), 14)
	player["attributes"] = {"strength": 4}
	player["perks"] = ["tough"]
	var state: Dictionary = CombatCore.create_state([enemy, player], [])
	eq(state.get("status", ""), CombatCore.STATUS_ONGOING, "боевой статус ongoing")
	eq(state.get("active_unit_id", ""), "player", "игрок ходит первым")
	eq(state.get("round", 0), 1, "первый раунд")
	eq(CombatCore.turn_order(state), ["player", "enemy_1"] as Array[String], "очередь: игрок → враги по id")
	eq(CombatCore.active_unit_id(state), "player", "активный юнит — игрок")
	var active: Dictionary = CombatCore.active_unit(state)
	eq(active.get("ap", -1), CombatCore.MAX_AP, "AP активного юнита в начале хода = 2")
	eq(active.get("ap", -1), 2, "MAX_AP = 2")
	eq(CombatCore.get_unit(state, "enemy_1").get("ap", -1), 0, "враг получает AP только в свой ход")
	eq(CombatCore.get_unit(state, "player").get("attributes", {}), {"strength": 4}, "характеристики скопированы")
	eq(CombatCore.get_unit(state, "player").get("perks", []), ["tough"], "перки скопированы")
	expect(not enemy.has("attributes"), "входной словарь юнита не мутируется")
	expect(not player.has("ap"), "нормализация не добавляет ap во входной словарь")
	eq(CombatCore.normalize_unit(player).has("weapon_id"), true, "у юнита есть поле weapon_id")
	eq(CombatCore.normalize_unit(player).has("jammed"), true, "у юнита есть поле jammed")
	eq(CombatCore.normalize_unit(player).has("jammed_until_end"), true, "у юнита есть поле jammed_until_end")
	eq(state.get("obstacles", []), [] as Array, "препятствий нет")
	eq((state.get("log", []) as Array).size(), 0, "журнал пуст на старте")


func test_end_turn_cycles_queue_resets_ap_and_increments_round() -> void:
	var state: Dictionary = _ongoing_state()
	eq(CombatCore.turn_order(state), ["player", "enemy_1", "enemy_2"] as Array[String], "очередь врагов по id")
	var moved: Dictionary = CombatCore.move_unit(state, "player", Vector2i(6, 5))
	eq(CombatCore.get_unit(moved, "player").get("ap", -1), 1, "ход потратил 1 AP")
	var enemy_1_turn: Dictionary = CombatCore.end_turn(moved)
	eq(enemy_1_turn.get("active_unit_id", ""), "enemy_1", "после игрока — enemy_1")
	eq(CombatCore.get_unit(enemy_1_turn, "enemy_1").get("ap", -1), 2, "враг начал ход с 2 AP")
	eq(CombatCore.get_unit(enemy_1_turn, "player").get("ap", -1), 0, "AP игрока сгорели в конце хода")
	eq(enemy_1_turn.get("round", 0), 1, "раунд ещё первый")

	var enemy_2_turn: Dictionary = CombatCore.end_turn(enemy_1_turn)
	eq(enemy_2_turn.get("active_unit_id", ""), "enemy_2", "после enemy_1 — enemy_2")
	eq(CombatCore.get_unit(enemy_2_turn, "enemy_2").get("ap", -1), 2, "enemy_2 начал ход с 2 AP")
	eq(CombatCore.get_unit(enemy_2_turn, "enemy_1").get("ap", -1), 0, "AP enemy_1 сгорели")

	var round_two: Dictionary = CombatCore.end_turn(enemy_2_turn)
	eq(round_two.get("active_unit_id", ""), "player", "после последнего врага снова игрок")
	eq(round_two.get("round", 0), 2, "раунд увеличился")
	eq(CombatCore.get_unit(round_two, "player").get("ap", -1), 2, "AP игрока восстановлены")
	eq((round_two.get("log", []) as Array).size(), 4, "в журнале ход и три конца хода")
	eq(((round_two.get("log", []) as Array)[0] as Dictionary).get("type", ""), "move", "первая запись — move")
	eq(((round_two.get("log", []) as Array)[1] as Dictionary).get("type", ""), "end_turn", "вторая запись — end_turn")


func test_movement_range_orthogonal_paths_and_ap_spending() -> void:
	var state: Dictionary = _ongoing_state()
	var reachable: Array[Vector2i] = CombatCore.reachable_cells(state, "player")
	eq(reachable.size(), 40, "из (5,5) достижимы 40 клеток за 4 шага")
	expect(not reachable.has(Vector2i(5, 5)), "стартовая клетка не входит в достижимые")
	expect(reachable.has(Vector2i(5, 1)), "4 клетки на север достижимы")
	expect(reachable.has(Vector2i(9, 5)), "4 клетки на восток достижимы")
	expect(reachable.has(Vector2i(1, 5)), "4 клетки на запад достижимы")
	expect(reachable.has(Vector2i(5, 9)), "4 клетки на юг достижимы")
	expect(not reachable.has(Vector2i(5, 0)), "5 клеток на север недостижимы")
	expect(not reachable.has(Vector2i(10, 5)), "5 клеток на восток недостижимы")
	eq(CombatCore.movement_path(state, "player", Vector2i(6, 6)).size(), 2, "диагональ требует двух ортогональных шагов")
	var first_four: Array[Vector2i] = []
	for index in range(4):
		first_four.append(reachable[index])
	eq(first_four, [Vector2i(5, 4), Vector2i(6, 5), Vector2i(5, 6), Vector2i(4, 5)] as Array[Vector2i], "порядок соседей С, В, Ю, З")

	eq(CombatCore.movement_path(state, "player", Vector2i(5, 1)), [Vector2i(5, 4), Vector2i(5, 3), Vector2i(5, 2), Vector2i(5, 1)] as Array[Vector2i], "путь на 4 клетки вверх")
	eq(CombatCore.movement_path(state, "player", Vector2i(7, 5)), [Vector2i(6, 5), Vector2i(7, 5)] as Array[Vector2i], "путь на 2 клетки вправо")
	eq(CombatCore.movement_path(state, "player", Vector2i(5, 5)), [] as Array[Vector2i], "стоять на месте нельзя")
	eq(CombatCore.movement_path(state, "player", Vector2i(10, 5)), [] as Array[Vector2i], "5 клеток — вне дальности")
	eq(CombatCore.movement_path(state, "player", Vector2i(-1, 5)), [] as Array[Vector2i], "вне сетки — пути нет")
	eq(CombatCore.can_move_to(state, "player", Vector2i(9, 5)), true, "дальность 4 разрешена")
	eq(CombatCore.can_move_to(state, "player", Vector2i(10, 5)), false, "дальность 5 запрещена")

	var moved: Dictionary = CombatCore.move_unit(state, "player", Vector2i(9, 5))
	expect(moved != state, "ход возвращает новое состояние")
	eq(CombatCore.get_unit(state, "player").get("cell", Vector2i(-9, -9)), Vector2i(5, 5), "исходное состояние не изменилось")
	eq(CombatCore.get_unit(state, "player").get("ap", -1), 2, "AP исходного состояния не изменились")
	eq((state.get("log", []) as Array).size(), 0, "журнал исходного состояния не изменился")
	var moved_unit: Dictionary = CombatCore.get_unit(moved, "player")
	eq(moved_unit.get("cell", Vector2i(-9, -9)), Vector2i(9, 5), "юнит переместился на 4 клетки")
	eq(moved_unit.get("ap", -1), 1, "перемещение стоит 1 AP независимо от дистанции")
	eq(((moved.get("log", []) as Array)[0] as Dictionary).get("from", Vector2i(-9, -9)), Vector2i(5, 5), "в журнале клетка отправления")
	eq(((moved.get("log", []) as Array)[0] as Dictionary).get("to", Vector2i(-9, -9)), Vector2i(9, 5), "в журнале клетка назначения")

	var second_move: Dictionary = CombatCore.move_unit(moved, "player", Vector2i(10, 5))
	eq(CombatCore.get_unit(second_move, "player").get("cell", Vector2i(-9, -9)), Vector2i(10, 5), "второе перемещение за ход")
	eq(CombatCore.get_unit(second_move, "player").get("ap", -1), 0, "после двух перемещений AP = 0")
	eq(CombatCore.reachable_cells(second_move, "player"), [] as Array[Vector2i], "без AP ходов нет")
	var no_ap: Dictionary = CombatCore.move_unit(second_move, "player", Vector2i(11, 5))
	eq(no_ap, second_move, "без AP состояние не меняется")
	eq(CombatCore.can_move_to(second_move, "player", Vector2i(11, 5)), false, "без AP ход недоступен")


func test_movement_blocks_obstacles_and_units_and_wrong_turn() -> void:
	var state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(5, 5), 14),
			_unit("enemy_1", "enemy", Vector2i(6, 5), 6),
			_unit("enemy_2", "enemy", Vector2i(8, 8), 8),
		],
		[
			{"cell": Vector2i(5, 4), "cover": "half"},
			Vector2i(4, 5),
		]
	)
	eq(CombatCore.obstacle_at(state, Vector2i(5, 4)).get("cover", ""), "half", "half-препятствие сохраняет cover")
	eq(CombatCore.obstacle_at(state, Vector2i(4, 5)).get("cover", ""), "full", "Vector2i-препятствие → full")
	var reachable: Array[Vector2i] = CombatCore.reachable_cells(state, "player")
	expect(not reachable.has(Vector2i(5, 4)), "препятствие half непроходимо")
	expect(not reachable.has(Vector2i(4, 5)), "препятствие full непроходимо")
	expect(not reachable.has(Vector2i(6, 5)), "клетка врага непроходима")
	eq(CombatCore.can_move_to(state, "player", Vector2i(5, 4)), false, "в препятствие ходить нельзя")
	eq(CombatCore.can_move_to(state, "player", Vector2i(6, 5)), false, "на врага ходить нельзя")
	eq(CombatCore.movement_path(state, "player", Vector2i(6, 5)), [] as Array[Vector2i], "путь на врага пуст")
	var path_to_free: Array[Vector2i] = CombatCore.movement_path(state, "player", Vector2i(7, 6))
	expect(not path_to_free.is_empty(), "обход препятствий существует")
	for cell in path_to_free:
		expect(cell != Vector2i(5, 4) and cell != Vector2i(4, 5) and cell != Vector2i(6, 5), "путь обходит препятствия и врага: %s" % str(cell))
	eq(CombatCore.move_unit(state, "enemy_1", Vector2i(6, 6)), state, "чужой ход отклоняется")
	eq(CombatCore.reachable_cells(state, "enemy_1"), [] as Array[Vector2i], "у неактивного юнита нет достижимых клеток")
	eq(CombatCore.can_move_to(state, "player", Vector2i(12, 5)), false, "клетка вне сетки недоступна")

	var around_state: Dictionary = CombatCore.create_state([
		_unit("player", "player", Vector2i(1, 1), 14),
		_unit("enemy_1", "enemy", Vector2i(2, 1), 6),
		_unit("enemy_2", "enemy", Vector2i(9, 9), 8),
	])
	var around_path: Array[Vector2i] = CombatCore.movement_path(around_state, "player", Vector2i(3, 1))
	eq(around_path.size(), 4, "сквозь врага нельзя — путь в обход длиннее на 2 шага")
	expect(not around_path.has(Vector2i(2, 1)), "враг не входит в путь")
	eq(around_path.back(), Vector2i(3, 1), "путь заканчивается в цели")


func test_victory_defeat_and_terminal_states_are_noop() -> void:
	var base: Dictionary = _ongoing_state()
	var dead_enemy_state: Dictionary = base.duplicate(true)
	dead_enemy_state["units"][0]["hp"] = 0
	dead_enemy_state["units"][0]["cell"] = Vector2i(6, 5)
	var alive: Dictionary = CombatCore.refresh_status(dead_enemy_state)
	eq(alive.get("status", ""), CombatCore.STATUS_ONGOING, "один враг ещё жив — бой идёт")
	eq(CombatCore.turn_order(alive), ["player", "enemy_1"] as Array[String], "мёртвый враг исключён из очереди")
	eq(CombatCore.can_move_to(alive, "player", Vector2i(6, 5)), true, "мёртвый враг не блокирует клетку")

	var victory_src: Dictionary = base.duplicate(true)
	for unit in (victory_src.get("units", []) as Array):
		if String((unit as Dictionary).get("team", "")) == "enemy":
			(unit as Dictionary)["hp"] = 0
	var victory: Dictionary = CombatCore.refresh_status(victory_src)
	eq(victory.get("status", ""), CombatCore.STATUS_VICTORY, "все враги мертвы — победа")
	eq(CombatCore.active_unit_id(victory), "", "при победе активного юнита нет")
	eq(CombatCore.turn_order(victory), ["player"] as Array[String], "в очереди остался только живой игрок")
	eq(CombatCore.move_unit(victory, "player", Vector2i(6, 5)), victory, "после победы ходить нельзя")
	eq(CombatCore.end_turn(victory), victory, "после победы конец хода — no-op")

	var defeat_src: Dictionary = base.duplicate(true)
	defeat_src["units"][1]["hp"] = 0
	var defeat: Dictionary = CombatCore.refresh_status(defeat_src)
	eq(defeat.get("status", ""), CombatCore.STATUS_DEFEAT, "HP игрока ≤ 0 — поражение")
	eq(CombatCore.active_unit_id(defeat), "", "при поражении активного юнита нет")
	eq(CombatCore.end_turn(defeat), defeat, "после поражения конец хода — no-op")

	var both_dead: Dictionary = base.duplicate(true)
	for unit in (both_dead.get("units", []) as Array):
		(unit as Dictionary)["hp"] = 0
	eq(CombatCore.refresh_status(both_dead).get("status", ""), CombatCore.STATUS_DEFEAT, "при обоих погибших приоритет — поражение")
	var only_player: Dictionary = CombatCore.create_state([_unit("player", "player", Vector2i(5, 5), 14)])
	eq(only_player.get("status", ""), CombatCore.STATUS_VICTORY, "без врагов — победа")
	var only_enemy: Dictionary = CombatCore.create_state([_unit("enemy_1", "enemy", Vector2i(5, 5), 6)])
	eq(only_enemy.get("status", ""), CombatCore.STATUS_DEFEAT, "без игрока — поражение")


func test_navigation_grid_is_isometric_astar_without_diagonals() -> void:
	var state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(1, 1), 14),
			_unit("enemy_1", "enemy", Vector2i(10, 10), 6),
		],
		[{"cell": Vector2i(4, 4), "cover": "half"}]
	)
	var grid: AStarGrid2D = CombatCore.navigation_grid(state, "player")
	eq(grid.region, Rect2i(0, 0, GridCore.WIDTH, GridCore.HEIGHT), "регион AStarGrid2D = 12×12")
	eq(
		grid.cell_size,
		Vector2(float(GridCore.TILE_WIDTH), float(GridCore.TILE_HEIGHT)),
		"размер клетки 32×16"
	)
	eq(grid.cell_shape, AStarGrid2D.CELL_SHAPE_ISOMETRIC_DOWN, "изометрическая форма сетки")
	eq(grid.diagonal_mode, AStarGrid2D.DIAGONAL_MODE_NEVER, "диагональные переходы запрещены")
	eq(
		grid.get_point_position(Vector2i(0, 0)),
		GridCore.cell_to_local(Vector2i(0, 0)),
		"точка клетки (0,0) совпадает с GridRules"
	)
	eq(
		grid.get_point_position(Vector2i(5, 5)),
		GridCore.cell_to_local(Vector2i(5, 5)),
		"точка клетки (5,5) совпадает с GridRules"
	)
	eq(grid.is_point_solid(Vector2i(1, 1)), false, "своя клетка не блокирует сетку")
	eq(grid.is_point_solid(Vector2i(10, 10)), true, "клетка живого врага непроходима")
	eq(grid.is_point_solid(Vector2i(4, 4)), true, "клетка препятствия непроходима")

	var diagonal_path: Array[Vector2i] = CombatCore.movement_path(state, "player", Vector2i(3, 3))
	eq(diagonal_path.size(), 4, "диагональная цель требует 4 ортогональных шага")
	eq(diagonal_path.back(), Vector2i(3, 3), "путь заканчивается в диагональной цели")
	var previous := Vector2i(1, 1)
	for step in diagonal_path:
		eq(
			absi(step.x - previous.x) + absi(step.y - previous.y),
			1,
			"шаг только ортогональный: %s → %s" % [str(previous), str(step)]
		)
		previous = step

	var corner_state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(1, 1), 14),
			_unit("enemy_1", "enemy", Vector2i(10, 10), 6),
		],
		[
			{"cell": Vector2i(2, 1), "cover": "half"},
			{"cell": Vector2i(1, 2), "cover": "half"},
		]
	)
	var corner_grid: AStarGrid2D = CombatCore.navigation_grid(corner_state, "player")
	eq(
		corner_grid.get_id_path(Vector2i(1, 1), Vector2i(2, 2)).size(),
		7,
		"срез угла запрещён: обход двух препятствий — 6 ортогональных шагов"
	)
	eq(
		CombatCore.movement_path(corner_state, "player", Vector2i(2, 2)),
		[] as Array[Vector2i],
		"обход в 6 шагов вне радиуса 4 — пути за ход нет"
	)
	var corner_reachable: Array[Vector2i] = CombatCore.reachable_cells(corner_state, "player")
	expect(not corner_reachable.has(Vector2i(2, 2)), "диагональ сквозь угол не входит в достижимые")


func test_line_of_sight_full_and_walls_block_half_and_none_do_not() -> void:
	var state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(10, 10), 14),
			_unit("enemy_1", "enemy", Vector2i(4, 7), 6),
		],
		[
			{"cell": Vector2i(3, 2), "cover": "full"},
			{"cell": Vector2i(6, 6), "cover": "half"},
			{"cell": Vector2i(2, 8), "cover": "none"},
			Vector2i(9, 3),
		]
	)
	expect(not CombatCore.has_los(state, Vector2i(1, 2), Vector2i(5, 2)), "full между клетками блокирует LOS")
	expect(not CombatCore.has_los(state, Vector2i(5, 2), Vector2i(1, 2)), "LOS симметрична")
	expect(CombatCore.has_los(state, Vector2i(1, 1), Vector2i(5, 1)), "full в стороне от линии не блокирует")
	expect(CombatCore.has_los(state, Vector2i(1, 2), Vector2i(2, 2)), "full за целью не мешает LOS")
	expect(not CombatCore.has_los(state, Vector2i(8, 3), Vector2i(10, 3)), "стена (Vector2i → full) блокирует LOS")
	expect(CombatCore.has_los(state, Vector2i(5, 6), Vector2i(7, 6)), "half не блокирует LOS")
	expect(CombatCore.has_los(state, Vector2i(1, 8), Vector2i(3, 8)), "none-препятствие не блокирует LOS")
	expect(CombatCore.has_los(state, Vector2i(2, 7), Vector2i(6, 7)), "юниты не блокируют LOS")
	expect(CombatCore.has_los(state, Vector2i(4, 3), Vector2i(4, 3)), "клетка видит саму себя")
	expect(not CombatCore.has_los(state, Vector2i(-1, 0), Vector2i(0, 0)), "вне сетки LOS нет (x)")
	expect(not CombatCore.has_los(state, Vector2i(0, 12), Vector2i(0, 0)), "вне сетки LOS нет (y)")
	expect(not CombatCore.has_los(state, Vector2i(2, 1), Vector2i(4, 3)), "full прямо на диагонали блокирует")
	expect(
		not CombatCore.has_los(state, Vector2i(2, 2), Vector2i(4, 4)),
		"full на углу диагонали перекрывает линию (суперпокрытие)"
	)


func test_half_cover_bonus_is_bypassed_from_flank_and_rear() -> void:
	var state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(3, 5), 14),
			_unit("enemy_1", "enemy", Vector2i(6, 5), 6),
		],
		[{"cell": Vector2i(5, 5), "cover": "half"}]
	)
	var target := Vector2i(6, 5)
	eq(CombatCore.cover_bonus(state, Vector2i(3, 5), target), 2, "half между атакующим и целью: +2")
	eq(CombatCore.cover_bonus(state, Vector2i(3, 5), target), CombatCore.HALF_COVER_BONUS, "HALF_COVER_BONUS = 2")
	eq(CombatCore.cover_bonus(state, Vector2i(4, 5), target), 2, "вплотную за укрытием бонус сохраняется")
	eq(CombatCore.cover_bonus(state, Vector2i(6, 3), target), 0, "фланг с севера: укрытие не между — 0")
	eq(CombatCore.cover_bonus(state, Vector2i(6, 7), target), 0, "фланг с юга: укрытие не между — 0")
	eq(CombatCore.cover_bonus(state, Vector2i(8, 5), target), 0, "тыл: укрытие за целью — 0")
	eq(CombatCore.cover_bonus(state, Vector2i(7, 3), target), 0, "диагональный фланг без укрытия на линии — 0")
	expect(CombatCore.has_los(state, Vector2i(6, 3), target), "с фланга LOS сохраняется")
	eq(CombatCore.cover_bonus(state, Vector2i(6, 4), target), 0, "вплотную к цели без клетки между — 0")
	eq(CombatCore.cover_bonus(state, target, target), 0, "сам себе укрытие не даёт")
	eq(CombatCore.cover_bonus(state, Vector2i(-1, 5), target), 0, "вне сетки — 0")

	# Позиционный манёвр: 2 AP — и атакующий на фланге, бонус снят.
	var flank_state: Dictionary = CombatCore.move_unit(state, "player", Vector2i(3, 3))
	flank_state = CombatCore.move_unit(flank_state, "player", Vector2i(6, 3))
	eq(CombatCore.get_unit(flank_state, "player").get("cell", GridCore.INVALID_CELL), Vector2i(6, 3), "игрок вышел на фланг")
	eq(CombatCore.cover_bonus(flank_state, Vector2i(6, 3), target), 0, "после манёвра на фланг цель теряет +2")
	expect(CombatCore.has_los(flank_state, Vector2i(6, 3), target), "LOS на фланге сохраняется")


func test_cover_bonus_none_full_and_non_stacking() -> void:
	var stacking_state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(1, 4), 14),
			_unit("enemy_1", "enemy", Vector2i(6, 4), 6),
		],
		[
			{"cell": Vector2i(2, 4), "cover": "half"},
			{"cell": Vector2i(3, 4), "cover": "half"},
		]
	)
	eq(
		CombatCore.cover_bonus(stacking_state, Vector2i(1, 4), Vector2i(6, 4)),
		2,
		"несколько half-клеток не складываются: всё равно +2"
	)
	var mixed_state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(1, 8), 14),
			_unit("enemy_1", "enemy", Vector2i(8, 8), 6),
		],
		[
			{"cell": Vector2i(3, 8), "cover": "none"},
			{"cell": Vector2i(6, 8), "cover": "full"},
		]
	)
	expect(CombatCore.has_los(mixed_state, Vector2i(1, 8), Vector2i(4, 8)), "none-препятствие не блокирует LOS")
	eq(CombatCore.cover_bonus(mixed_state, Vector2i(1, 8), Vector2i(4, 8)), 0, "none-препятствие не даёт бонуса")
	expect(
		not CombatCore.has_los(mixed_state, Vector2i(1, 8), Vector2i(8, 8)),
		"full блокирует LOS на линии к цели за ним"
	)
	eq(CombatCore.cover_bonus(mixed_state, Vector2i(1, 8), Vector2i(8, 8)), 0, "при заблокированной LOS бонуса нет")
	eq(CombatCore.cover_bonus(mixed_state, Vector2i(20, 8), Vector2i(8, 8)), 0, "атакующий вне сетки — 0")


func test_astar_paths_detour_around_full_obstacles() -> void:
	var state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(4, 5), 14),
			_unit("enemy_1", "enemy", Vector2i(11, 0), 6),
		],
		[
			{"cell": Vector2i(5, 5), "cover": "full"},
			{"cell": Vector2i(5, 4), "cover": "full"},
		]
	)
	var path: Array[Vector2i] = CombatCore.movement_path(state, "player", Vector2i(6, 5))
	eq(
		path,
		[Vector2i(4, 6), Vector2i(5, 6), Vector2i(6, 6), Vector2i(6, 5)] as Array[Vector2i],
		"AStarGrid2D обходит full-стену за 4 ортогональных шага"
	)
	var reachable: Array[Vector2i] = CombatCore.reachable_cells(state, "player")
	expect(reachable.has(Vector2i(6, 5)), "цель за стеной достижима обходом")
	expect(not reachable.has(Vector2i(5, 5)) and not reachable.has(Vector2i(5, 4)), "клетки стены не в достижимых")
	var moved: Dictionary = CombatCore.move_unit(state, "player", Vector2i(6, 5))
	eq(CombatCore.get_unit(moved, "player").get("cell", GridCore.INVALID_CELL), Vector2i(6, 5), "перемещение по обходному пути")
	eq(CombatCore.get_unit(moved, "player").get("ap", 0), 1, "перемещение по обходу стоит 1 AP")

	var wall_state: Dictionary = CombatCore.create_state(
		[
			_unit("player", "player", Vector2i(4, 5), 14),
			_unit("enemy_1", "enemy", Vector2i(11, 0), 6),
		],
		[
			{"cell": Vector2i(5, 4), "cover": "full"},
			{"cell": Vector2i(5, 5), "cover": "full"},
			{"cell": Vector2i(5, 6), "cover": "full"},
		]
	)
	eq(CombatCore.can_move_to(wall_state, "player", Vector2i(6, 5)), false, "обход длинной стены — 6 шагов, вне радиуса 4")
	eq(
		CombatCore.movement_path(wall_state, "player", Vector2i(6, 5)),
		[] as Array[Vector2i],
		"путь за длинной стеной за ход недостижим"
	)
	var wall_reachable: Array[Vector2i] = CombatCore.reachable_cells(wall_state, "player")
	expect(not wall_reachable.has(Vector2i(6, 5)), "клетка за длинной стеной не в достижимых")
	expect(wall_reachable.has(Vector2i(4, 3)), "клетки вдоль стены достижимы")


func test_weapon_data_and_catalog_are_valid_and_loaded_from_data() -> void:
	var weapons: Dictionary = _weapons()
	expect(weapons.has("wpn_pistol"), "data/weapons/wpn_pistol.json существует")
	expect(weapons.has("wpn_carbine"), "data/weapons/wpn_carbine.json существует")
	eq(String((weapons.get("wpn_pistol", {}) as Dictionary).get("name_key", "")), "item.wpn_pistol.name", "ключ имени пистолета")
	for weapon_id in ["wpn_pistol", "wpn_carbine"]:
		var def: Dictionary = weapons.get(weapon_id, {})
		eq(String(def.get("id", "")), weapon_id, "id оружия %s" % weapon_id)
		var damage: int = int(def.get("damage", 0))
		var range_value: int = int(def.get("range", 0))
		expect(damage >= 3 and damage <= 5, "урон %s в диапазоне GDD 3–5" % weapon_id)
		expect(range_value >= 1, "дальность %s положительна" % weapon_id)
		expect(String(def.get("name_key", "")).begins_with("item."), "ключ имени %s" % weapon_id)
		expect(String(def.get("description_key", "")).begins_with("item."), "ключ описания %s" % weapon_id)

	var presets: Dictionary = _load_json("res://data/characters/presets.json")
	for preset_id in presets.keys():
		var preset_value: Variant = presets[preset_id]
		if not (preset_value is Dictionary):
			continue
		var equipment: Variant = (preset_value as Dictionary).get("equipment", {})
		if not (equipment is Dictionary):
			continue
		for item_id in (equipment as Dictionary).keys():
			if String(item_id).begins_with("wpn_"):
				expect(weapons.has(String(item_id)), "оружие %s из пресета %s описано в data/weapons" % [item_id, preset_id])

	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(6, 2), 6, "")
	var state: Dictionary = _combat_state(player, enemy)
	var pistol: Dictionary = CombatCore.weapon_def(state, "wpn_pistol")
	eq(pistol.get("damage", 0), int((weapons["wpn_pistol"] as Dictionary).get("damage", 0)), "каталог состояния отдаёт урон пистолета")
	eq(pistol.get("range", 0), int((weapons["wpn_pistol"] as Dictionary).get("range", 0)), "каталог состояния отдаёт дальность пистолета")
	eq(CombatCore.weapon_def(state, "missing"), {}, "неизвестное оружие → {}")
	eq(CombatCore.weapon_def(state, ""), {}, "пустой id оружия → {}")

	var bad_state: Dictionary = CombatCore.create_state([player], [], {
		"weapons": {
			"wpn_bad": {"damage": 0, "range": 5},
			"wpn_ok": {"damage": 4.0, "range": 6.0},
			"wpn_str": "bad",
			"wpn_range": {"damage": 3, "range": -1},
		},
		"perks": {"lucky": "bad", "tough": {"effects": {"max_hp": 3}}},
	})
	eq(CombatCore.weapon_def(bad_state, "wpn_bad"), {}, "нулевой урон отбрасывается")
	eq(CombatCore.weapon_def(bad_state, "wpn_str"), {}, "нечисловое оружие отбрасывается")
	eq(CombatCore.weapon_def(bad_state, "wpn_range"), {}, "отрицательная дальность отбрасывается")
	eq(CombatCore.weapon_def(bad_state, "wpn_ok").get("damage", 0), 4, "float из JSON приводится к int")
	eq(CombatCore.weapon_def(bad_state, "wpn_ok").get("range", 0), 6, "дальность из JSON")
	var bad_catalog: Dictionary = bad_state.get("catalog", {})
	var bad_perks: Dictionary = bad_catalog.get("perks", {})
	eq((bad_perks.get("tough", {}) as Dictionary).get("effects", {}).get("max_hp", 0), 3, "словарь перков сохраняется")
	expect(not bad_perks.has("lucky"), "некорректный перк отбрасывается")


func test_normal_shot_outcomes_damage_crit_fail_jam_and_ap() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(6, 2), 8, "")
	var state: Dictionary = _combat_state(player, enemy)

	var failed: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", false, _checker_for_dice([5]))
	eq(CombatCore.get_unit(failed, "enemy_1").get("hp", -1), 8, "провал выстрела: 0 урона")
	eq(CombatCore.get_unit(failed, "player").get("ap", -1), 1, "выстрел тратит 1 AP даже при провале")
	eq(CombatCore.get_unit(failed, "player").get("jammed", true), false, "обычный провал не клинит оружие")
	var failed_log: Dictionary = _last_log(failed)
	eq(failed_log.get("type", ""), "shot", "в журнале тип shot")
	eq(failed_log.get("difficulty", 0), 10, "сложность выстрела 10 без укрытия")
	eq(failed_log.get("total", 0), 7, "итог 5 + firearms 2")
	eq(failed_log.get("outcome", -1), SkillCore.Outcome.FAILURE, "исход failure")
	eq(failed_log.get("damage", -1), 0, "в журнале 0 урона")
	eq(failed_log.get("jammed", true), false, "в журнале нет клина")

	var hit: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", false, _checker_for_dice([10]))
	eq(CombatCore.get_unit(hit, "enemy_1").get("hp", -1), 8 - base_damage, "успех наносит урон оружия")
	eq(CombatCore.get_unit(hit, "player").get("ap", -1), 1, "успешный выстрел тратит 1 AP")
	var hit_log: Dictionary = _last_log(hit)
	eq(hit_log.get("outcome", -1), SkillCore.Outcome.SUCCESS, "исход success")
	eq(hit_log.get("damage", -1), base_damage, "урон успеха = урон оружия")
	eq(hit_log.get("target_hp", -1), 8 - base_damage, "в журнале остаток HP цели")
	eq(hit_log.get("die", 0), 10, "в журнале бросок d20")

	var crit: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", false, _checker_for_dice([20]))
	eq(CombatCore.get_unit(crit, "enemy_1").get("hp", -1), 8 - base_damage * 2, "крит. успех удваивает урон")
	eq(_last_log(crit).get("damage", -1), base_damage * 2, "в журнале двойной урон")
	eq(_last_log(crit).get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "исход critical_success")

	eq(CombatCore.get_unit(state, "player").get("ap", -1), 2, "исходное состояние не изменилось (AP)")
	eq(CombatCore.get_unit(state, "enemy_1").get("hp", -1), 8, "исходное состояние не изменилось (HP)")
	eq((state.get("log", []) as Array).size(), 0, "исходный журнал пуст")

	var critical_shooter: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 10})
	var critical_state: Dictionary = _combat_state(critical_shooter, enemy)
	var jammed: Dictionary = CombatCore.resolve_shot(critical_state, "player", "enemy_1", false, _checker_for_dice([1]))
	eq(CombatCore.get_unit(jammed, "enemy_1").get("hp", -1), 8, "крит. провал выстрела: 0 урона")
	eq(CombatCore.get_unit(jammed, "player").get("ap", -1), 1, "крит. провал тратит 1 AP")
	eq(CombatCore.get_unit(jammed, "player").get("jammed", false), true, "крит. провал клинит оружие")
	eq(CombatCore.get_unit(jammed, "player").get("jammed_until_end", true), false, "первый клин не до конца боя")
	var jammed_log: Dictionary = _last_log(jammed)
	eq(jammed_log.get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "исход critical_failure")
	eq(jammed_log.get("jammed", false), true, "в журнале отмечен клин")


func test_shot_validation_cover_los_range_ap_and_malformed_check() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 1})
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(6, 2), 8, "")

	var cover_state: Dictionary = _combat_state(
		player, enemy, [{"cell": Vector2i(4, 2), "cover": "half"}]
	)
	var covered: Dictionary = CombatCore.resolve_shot(cover_state, "player", "enemy_1", false, _checker_for_dice([10]))
	eq(CombatCore.get_unit(covered, "enemy_1").get("hp", -1), 8, "half-укрытие между: итог 11 против сложности 12 — провал")
	eq(_last_log(covered).get("difficulty", 0), 12, "сложность выстрела 10 + 2 за half-укрытие")
	eq(_last_log(covered).get("total", 0), 11, "итог с half-укрытием")
	eq(CombatCore.get_unit(covered, "player").get("ap", -1), 1, "провал по укрытию всё равно тратит AP")

	var open_state: Dictionary = _combat_state(player, enemy)
	var opened: Dictionary = CombatCore.resolve_shot(open_state, "player", "enemy_1", false, _checker_for_dice([10]))
	eq(CombatCore.get_unit(opened, "enemy_1").get("hp", -1), 8 - base_damage, "без укрытия тот же бросок — успех")
	eq(_last_log(opened).get("difficulty", 0), 10, "без укрытия сложность 10")

	var flank_player: Dictionary = _fighter("player", "player", Vector2i(6, 3), 14, "wpn_pistol", {"firearms": 1})
	var flank_state: Dictionary = _combat_state(
		flank_player, enemy, [{"cell": Vector2i(4, 2), "cover": "half"}]
	)
	var flanked: Dictionary = CombatCore.resolve_shot(flank_state, "player", "enemy_1", false, _checker_for_dice([10]))
	eq(_last_log(flanked).get("difficulty", 0), 10, "с фланга half-укрытие не даёт +2")
	eq(CombatCore.get_unit(flanked, "enemy_1").get("hp", -1), 8 - base_damage, "выстрел с фланга успешен")

	var blocked_state: Dictionary = _combat_state(
		player, enemy, [{"cell": Vector2i(4, 2), "cover": "full"}]
	)
	var blocked_check: Dictionary = _counting_checker()
	var blocked_result: Dictionary = CombatCore.resolve_shot(
		blocked_state, "player", "enemy_1", false, blocked_check["fn"]
	)
	eq(blocked_result, blocked_state, "full-укрытие блокирует LOS — выстрел недоступен")
	eq((blocked_check["box"] as Dictionary)["calls"], 0, "недоступный выстрел не вызывает проверку")

	var far_player: Dictionary = _fighter("player", "player", Vector2i(0, 0), 14, "wpn_pistol", {"firearms": 10})
	var far_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(11, 11), 8, "")
	var far_state: Dictionary = _combat_state(far_player, far_enemy)
	var far_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(far_state, "player", "enemy_1", false, far_check["fn"]),
		far_state,
		"цель вне дальности оружия — выстрел недоступен"
	)
	eq((far_check["box"] as Dictionary)["calls"], 0, "выстрел вне дальности не вызывает проверку")

	var unarmed: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "", {"firearms": 10})
	var unarmed_state: Dictionary = _combat_state(unarmed, enemy)
	var unarmed_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(unarmed_state, "player", "enemy_1", false, unarmed_check["fn"]),
		unarmed_state,
		"без оружия стрелять нельзя"
	)
	eq((unarmed_check["box"] as Dictionary)["calls"], 0, "выстрел без оружия не вызывает проверку")

	var jammed_player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 10})
	jammed_player["jammed"] = true
	var jammed_state: Dictionary = _combat_state(jammed_player, enemy)
	var jammed_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(jammed_state, "player", "enemy_1", false, jammed_check["fn"]),
		jammed_state,
		"заклиненное оружие нельзя использовать для стрельбы"
	)
	eq(
		CombatCore.resolve_shot(jammed_state, "player", "enemy_1", true, jammed_check["fn"]),
		jammed_state,
		"прицельный выстрел при клине недоступен"
	)
	eq((jammed_check["box"] as Dictionary)["calls"], 0, "выстрел при клине не вызывает проверку")

	var enemy_turn: Dictionary = CombatCore.end_turn(open_state)
	var turn_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(enemy_turn, "player", "enemy_1", false, turn_check["fn"]),
		enemy_turn,
		"стрелять может только активный юнит"
	)
	eq((turn_check["box"] as Dictionary)["calls"], 0, "чужой ход не вызывает проверку")

	var ally: Dictionary = _fighter("ally", "player", Vector2i(2, 4), 10, "wpn_pistol", {"firearms": 2})
	var team_state: Dictionary = CombatCore.create_state(
		[player, ally, enemy], [], _catalog()
	)
	var team_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(team_state, "player", "ally", false, team_check["fn"]),
		team_state,
		"стрелять по союзнику нельзя"
	)
	eq((team_check["box"] as Dictionary)["calls"], 0, "выстрел по союзнику не вызывает проверку")

	var dead_enemy: Dictionary = _fighter("enemy_2", "enemy", Vector2i(3, 2), 8, "")
	dead_enemy["hp"] = 0
	var dead_state: Dictionary = CombatCore.create_state(
		[player, enemy, dead_enemy], [], _catalog()
	)
	var dead_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(dead_state, "player", "enemy_2", false, dead_check["fn"]),
		dead_state,
		"по мёртвой цели стрелять нельзя"
	)
	eq((dead_check["box"] as Dictionary)["calls"], 0, "выстрел по мёртвой цели не вызывает проверку")

	# Одно очко AP потрачено перемещением: обычный выстрел доступен, прицельный — нет.
	var moved: Dictionary = CombatCore.move_unit(open_state, "player", Vector2i(3, 2))
	eq(CombatCore.get_unit(moved, "player").get("ap", -1), 1, "перемещение оставило 1 AP")
	var moved_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(moved, "player", "enemy_1", true, moved_check["fn"]),
		moved,
		"прицельный выстрел требует 2 AP"
	)
	eq((moved_check["box"] as Dictionary)["calls"], 0, "прицельный без 2 AP не вызывает проверку")
	var normal_check: Dictionary = _counting_checker()
	var normal_after_move: Dictionary = CombatCore.resolve_shot(
		moved, "player", "enemy_1", false, normal_check["fn"]
	)
	eq((normal_check["box"] as Dictionary)["calls"], 1, "обычный выстрел с 1 AP доступен")
	eq(CombatCore.get_unit(normal_after_move, "player").get("ap", -1), 0, "обычный выстрел потратил последнее AP")

	var malformed_fn: Callable = func(
		_actor: Dictionary,
		_primary: StringName,
		_difficulty: int,
		_secondary: StringName,
		_extra_modifier: int
	) -> Dictionary:
		return {"outcome": 99, "die": 10, "total": 10}
	eq(
		CombatCore.resolve_shot(open_state, "player", "enemy_1", false, malformed_fn),
		open_state,
		"некорректный результат проверки — no-op"
	)
	eq(
		CombatCore.resolve_shot(open_state, "player", "enemy_1", false, Callable()),
		open_state,
		"без check_fn выстрел недоступен"
	)


func test_aimed_shot_costs_two_ap_applies_minus_two_and_bonus_damage() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 2), 20, "")
	var state: Dictionary = _combat_state(player, enemy)

	var hit: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", true, _checker_for_dice([12]))
	eq(CombatCore.get_unit(hit, "player").get("ap", -1), 0, "прицельный выстрел тратит 2 AP")
	eq(CombatCore.get_unit(hit, "enemy_1").get("hp", -1), 20 - (base_damage + 2), "урон прицельного выстрела = урон оружия + 2")
	var hit_log: Dictionary = _last_log(hit)
	eq(hit_log.get("aimed", false), true, "в журнале aimed=true")
	eq(hit_log.get("modifier", 0), -2, "прицельный выстрел: модификатор −2")
	eq(hit_log.get("total", 0), 12, "итог 12 + firearms 2 − 2")
	eq(hit_log.get("difficulty", 0), 10, "сложность прицельного выстрела 10 + укрытие")
	eq(hit_log.get("outcome", -1), SkillCore.Outcome.SUCCESS, "прицельный успех")
	eq(hit_log.get("damage", -1), base_damage + 2, "в журнале урон + 2")

	var missed: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", true, _checker_for_dice([9]))
	eq(CombatCore.get_unit(missed, "enemy_1").get("hp", -1), 20, "прицельный с итогом 9 против 10 — провал")
	eq(_last_log(missed).get("damage", -1), 0, "промах прицельного — 0 урона")
	eq(CombatCore.get_unit(missed, "player").get("ap", -1), 0, "провал прицельного всё равно тратит 2 AP")
	var normal_same_die: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", false, _checker_for_dice([9]))
	eq(CombatCore.get_unit(normal_same_die, "enemy_1").get("hp", -1), 20 - base_damage, "обычный выстрел с тем же броском 9 успешен (11 против 10)")

	var crit: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", true, _checker_for_dice([20]))
	eq(CombatCore.get_unit(crit, "enemy_1").get("hp", -1), 20 - (base_damage + 2) * 2, "крит прицельного: (урон + 2) × 2")
	eq(_last_log(crit).get("damage", -1), (base_damage + 2) * 2, "в журнале (урон + 2) × 2")
	eq(_last_log(crit).get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "крит прицельного — critical_success")
	eq(CombatCore.get_unit(crit, "player").get("ap", -1), 0, "крит прицельного потратил 2 AP")

	var critical_shooter: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 10})
	var critical_state: Dictionary = _combat_state(critical_shooter, enemy)
	var jammed: Dictionary = CombatCore.resolve_shot(critical_state, "player", "enemy_1", true, _checker_for_dice([1]))
	eq(CombatCore.get_unit(jammed, "enemy_1").get("hp", -1), 20, "крит. провал прицельного: 0 урона")
	eq(CombatCore.get_unit(jammed, "player").get("jammed", false), true, "крит. провал прицельного клинит оружие")
	eq(CombatCore.get_unit(jammed, "player").get("ap", -1), 0, "крит. провал прицельного тратит 2 AP")
	eq(_last_log(jammed).get("jammed", false), true, "в журнале прицельного клин")

	var covered_state: Dictionary = _combat_state(
		player, enemy, [{"cell": Vector2i(4, 2), "cover": "half"}]
	)
	var covered: Dictionary = CombatCore.resolve_shot(covered_state, "player", "enemy_1", true, _checker_for_dice([12]))
	eq(_last_log(covered).get("difficulty", 0), 12, "прицельный учитывает half-укрытие: сложность 12")
	eq(_last_log(covered).get("modifier", 0), -2, "и модификатор −2")
	eq(_last_log(covered).get("total", 0), 12, "итог 12 + 2 − 2 = 12 против 12 — успех")
	eq(CombatCore.get_unit(covered, "enemy_1").get("hp", -1), 20 - (base_damage + 2), "прицельный в укрытии наносит урон + 2")


func test_lucky_and_unlucky_affect_shots_and_jam_repair() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 2), 20, "")

	var lucky_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 8}, ["lucky"]
	)
	var lucky_state: Dictionary = _combat_state(lucky_player, enemy)
	var lucky_shot: Dictionary = CombatCore.resolve_shot(lucky_state, "player", "enemy_1", false, _checker_for_dice([1]))
	eq(_last_log(lucky_shot).get("outcome", -1), SkillCore.Outcome.SUCCESS, "lucky: натуральная 1 + 8 + 1 = 10 — успех")
	eq(_last_log(lucky_shot).get("total", 0), 10, "lucky добавляет +1 к броску")
	eq(CombatCore.get_unit(lucky_shot, "player").get("jammed", true), false, "lucky отменяет крит. провал и клин на 1")
	eq(CombatCore.get_unit(lucky_shot, "enemy_1").get("hp", -1), 20 - base_damage, "lucky: урон успешного выстрела")

	var unlucky_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 8}, ["unlucky"]
	)
	var unlucky_state: Dictionary = _combat_state(unlucky_player, enemy)
	var unlucky_fail: Dictionary = CombatCore.resolve_shot(unlucky_state, "player", "enemy_1", false, _checker_for_dice([2]))
	eq(_last_log(unlucky_fail).get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "unlucky: натуральная 2 — крит. провал")
	eq(_last_log(unlucky_fail).get("total", 0), 9, "unlucky: −1 к броску (2 + 8 − 1)")
	eq(CombatCore.get_unit(unlucky_fail, "enemy_1").get("hp", -1), 20, "unlucky крит. провал: 0 урона")
	eq(CombatCore.get_unit(unlucky_fail, "player").get("jammed", false), true, "unlucky крит. провал клинит оружие")
	eq(CombatCore.get_unit(unlucky_fail, "player").get("jammed_until_end", true), false, "клин от выстрела не до конца боя")

	var unlucky_ok: Dictionary = CombatCore.resolve_shot(unlucky_state, "player", "enemy_1", false, _checker_for_dice([3]))
	eq(_last_log(unlucky_ok).get("outcome", -1), SkillCore.Outcome.SUCCESS, "unlucky: натуральная 3 — не крит. провал (итог 10)")
	eq(_last_log(unlucky_ok).get("total", 0), 10, "итог 3 + 8 − 1 = 10")
	eq(CombatCore.get_unit(unlucky_ok, "player").get("jammed", true), false, "обычный успех не клинит")
	eq(CombatCore.get_unit(unlucky_ok, "enemy_1").get("hp", -1), 20 - base_damage, "unlucky: урон успешного выстрела")

	var lucky_mechanic: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"mechanics": 10}, ["lucky"]
	)
	lucky_mechanic["jammed"] = true
	var lucky_repair_state: Dictionary = _combat_state(lucky_mechanic, enemy)
	var lucky_repair: Dictionary = CombatCore.repair_jam(lucky_repair_state, "player", _checker_for_dice([1]))
	eq(_last_log(lucky_repair).get("outcome", -1), SkillCore.Outcome.SUCCESS, "lucky: починка на 1 — успех (1 + 10 + 1 = 12)")
	eq(CombatCore.get_unit(lucky_repair, "player").get("jammed", true), false, "lucky снимает клин на 1")
	eq(CombatCore.get_unit(lucky_repair, "player").get("jammed_until_end", true), false, "клин не до конца боя")
	eq(CombatCore.get_unit(lucky_repair, "player").get("ap", -1), 1, "успешная починка потратила 1 AP")

	var lucky_weak: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"mechanics": 9}, ["lucky"]
	)
	lucky_weak["jammed"] = true
	var lucky_weak_state: Dictionary = _combat_state(lucky_weak, enemy)
	var lucky_weak_result: Dictionary = CombatCore.repair_jam(lucky_weak_state, "player", _checker_for_dice([1]))
	eq(_last_log(lucky_weak_result).get("outcome", -1), SkillCore.Outcome.FAILURE, "lucky: 1 + 9 + 1 = 11 < 12 — обычный провал, не крит")
	eq(CombatCore.get_unit(lucky_weak_result, "player").get("jammed", false), true, "провал починки оставляет клин")
	eq(CombatCore.get_unit(lucky_weak_result, "player").get("jammed_until_end", true), false, "обычный провал не клинит до конца боя")
	eq(CombatCore.get_unit(lucky_weak_result, "player").get("ap", -1), 0, "провал починки обнуляет AP")

	var unlucky_mechanic: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"mechanics": 10}, ["unlucky"]
	)
	unlucky_mechanic["jammed"] = true
	var unlucky_repair_state: Dictionary = _combat_state(unlucky_mechanic, enemy)
	var unlucky_repair: Dictionary = CombatCore.repair_jam(unlucky_repair_state, "player", _checker_for_dice([2]))
	eq(_last_log(unlucky_repair).get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "unlucky: починка на 2 — крит. провал")
	eq(CombatCore.get_unit(unlucky_repair, "player").get("jammed_until_end", false), true, "крит. провал починки — клин до конца боя")
	eq(CombatCore.get_unit(unlucky_repair, "player").get("ap", -1), 0, "крит. провал починки обнуляет AP")


func test_repair_jam_outcomes_ap_and_permanent_jam() -> void:
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"mechanics": 2, "firearms": 2}
	)
	player["jammed"] = true
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(4, 2), 8, "")
	var state: Dictionary = _combat_state(player, enemy)

	var fixed: Dictionary = CombatCore.repair_jam(state, "player", _checker_for_dice([9]))
	eq(_last_log(fixed).get("type", ""), "repair_jam", "в журнале тип repair_jam")
	eq(_last_log(fixed).get("difficulty", 0), 12, "сложность починки 12")
	eq(_last_log(fixed).get("total", 0), 12, "mechanics 2 + половина firearms 2 + бросок 9 = 12")
	eq(_last_log(fixed).get("outcome", -1), SkillCore.Outcome.SUCCESS, "починка успешна")
	eq(_last_log(fixed).get("repaired", false), true, "в журнале repaired=true")
	var fixed_unit: Dictionary = CombatCore.get_unit(fixed, "player")
	eq(fixed_unit.get("jammed", true), false, "успех снимает клин")
	eq(fixed_unit.get("jammed_until_end", true), false, "клин снят не до конца боя")
	eq(fixed_unit.get("ap", -1), 1, "успешная починка тратит 1 AP и не возвращает его")
	eq(_last_log(fixed).get("ap_restored", -1), 0, "успех не возвращает AP")
	eq(CombatCore.get_unit(state, "player").get("jammed", false), true, "исходное состояние не изменилось")

	var crit: Dictionary = CombatCore.repair_jam(state, "player", _checker_for_dice([20]))
	var crit_unit: Dictionary = CombatCore.get_unit(crit, "player")
	eq(crit_unit.get("jammed", true), false, "крит. успех снимает клин")
	eq(crit_unit.get("ap", -1), 2, "крит. успех возвращает 1 AP (2 − 1 + 1 = 2)")
	eq(_last_log(crit).get("ap_restored", 0), 1, "в журнале возврат 1 AP")
	eq(_last_log(crit).get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "крит. успех починки")

	var moved: Dictionary = CombatCore.move_unit(state, "player", Vector2i(2, 3))
	eq(CombatCore.get_unit(moved, "player").get("ap", -1), 1, "перед починкой осталось 1 AP")
	var crit_low: Dictionary = CombatCore.repair_jam(moved, "player", _checker_for_dice([20]))
	eq(CombatCore.get_unit(crit_low, "player").get("ap", -1), 1, "крит. успех с 1 AP возвращает потраченное AP (1 − 1 + 1 = 1)")
	eq(_last_log(crit_low).get("ap_restored", 0), 1, "возврат AP с 1 AP")
	expect(CombatCore.get_unit(crit_low, "player").get("ap", 0) <= CombatCore.MAX_AP, "AP не превышает MAX_AP")

	var failed: Dictionary = CombatCore.repair_jam(state, "player", _checker_for_dice([2]))
	var failed_unit: Dictionary = CombatCore.get_unit(failed, "player")
	eq(failed_unit.get("jammed", false), true, "провал оставляет клин")
	eq(failed_unit.get("jammed_until_end", true), false, "провал не клинит до конца боя")
	eq(failed_unit.get("ap", -1), 0, "провал обнуляет оставшиеся AP")
	eq(_last_log(failed).get("repaired", true), false, "в журнале repaired=false")
	eq(_last_log(failed).get("outcome", -1), SkillCore.Outcome.FAILURE, "провал починки")

	var broken: Dictionary = CombatCore.repair_jam(state, "player", _checker_for_dice([1]))
	var broken_unit: Dictionary = CombatCore.get_unit(broken, "player")
	eq(broken_unit.get("jammed", false), true, "крит. провал оставляет клин")
	eq(broken_unit.get("jammed_until_end", false), true, "крит. провал починки — клин до конца боя")
	eq(broken_unit.get("ap", -1), 0, "крит. провал обнуляет AP")
	eq(_last_log(broken).get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "крит. провал починки")
	eq(_last_log(broken).get("jammed_until_end", false), true, "в журнале клин до конца боя")

	var broken_check: Dictionary = _counting_checker()
	eq(
		CombatCore.repair_jam(broken, "player", broken_check["fn"]),
		broken,
		"клин до конца боя починить нельзя"
	)
	eq((broken_check["box"] as Dictionary)["calls"], 0, "недоступная починка не вызывает проверку")
	var shot_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(broken, "player", "enemy_1", false, shot_check["fn"]),
		broken,
		"с заклиненным до конца боя оружием стрелять нельзя"
	)
	eq((shot_check["box"] as Dictionary)["calls"], 0, "выстрел с вечным клином не вызывает проверку")

	var after_enemy: Dictionary = CombatCore.end_turn(broken)
	var after_round: Dictionary = CombatCore.end_turn(after_enemy)
	eq(after_round.get("active_unit_id", ""), "player", "ход вернулся к игроку")
	eq(CombatCore.get_unit(after_round, "player").get("ap", -1), 2, "новый ход восстановил AP")
	eq(CombatCore.get_unit(after_round, "player").get("jammed_until_end", false), true, "клин до конца боя переживает смену хода")
	eq(
		CombatCore.repair_jam(after_round, "player", broken_check["fn"]),
		after_round,
		"в новом ходу вечный клин тоже не починить"
	)

	var healthy: Dictionary = _combat_state(
		_fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"mechanics": 10}),
		enemy
	)
	var healthy_check: Dictionary = _counting_checker()
	eq(
		CombatCore.repair_jam(healthy, "player", healthy_check["fn"]),
		healthy,
		"без клина починка недоступна"
	)
	eq((healthy_check["box"] as Dictionary)["calls"], 0, "починка без клина не вызывает проверку")

	var spent: Dictionary = CombatCore.move_unit(state, "player", Vector2i(2, 3))
	spent = CombatCore.move_unit(spent, "player", Vector2i(2, 4))
	eq(CombatCore.get_unit(spent, "player").get("ap", -1), 0, "AP закончились")
	var spent_check: Dictionary = _counting_checker()
	eq(
		CombatCore.repair_jam(spent, "player", spent_check["fn"]),
		spent,
		"без AP починка недоступна"
	)
	eq((spent_check["box"] as Dictionary)["calls"], 0, "починка без AP не вызывает проверку")


func test_melee_attacks_adjacent_ignore_cover_and_use_melee_damage_perks() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"melee": 2}
	)
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 20, "")
	var state: Dictionary = _combat_state(player, enemy)

	var hit: Dictionary = CombatCore.resolve_melee(state, "player", "enemy_1", _checker_for_dice([10]))
	eq(CombatCore.get_unit(hit, "player").get("ap", -1), 1, "ближний бой тратит 1 AP")
	eq(CombatCore.get_unit(hit, "enemy_1").get("hp", -1), 20 - base_damage, "успех ближнего боя наносит урон оружия")
	var hit_log: Dictionary = _last_log(hit)
	eq(hit_log.get("type", ""), "melee", "в журнале тип melee")
	eq(hit_log.get("difficulty", 0), 10, "сложность ближнего боя 10 (без укрытия)")
	eq(hit_log.get("total", 0), 12, "итог 10 + melee 2")
	eq(hit_log.get("outcome", -1), SkillCore.Outcome.SUCCESS, "успех ближнего боя")
	eq(hit_log.get("damage", -1), base_damage, "в журнале урон ближнего боя")

	var crit: Dictionary = CombatCore.resolve_melee(state, "player", "enemy_1", _checker_for_dice([20]))
	eq(CombatCore.get_unit(crit, "enemy_1").get("hp", -1), 20 - base_damage * 2, "крит. успех ближнего боя удваивает урон")
	eq(_last_log(crit).get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "крит. успех ближнего боя")

	var missed: Dictionary = CombatCore.resolve_melee(state, "player", "enemy_1", _checker_for_dice([5]))
	eq(CombatCore.get_unit(missed, "enemy_1").get("hp", -1), 20, "провал ближнего боя — 0 урона")
	eq(CombatCore.get_unit(missed, "player").get("ap", -1), 1, "провал ближнего боя тратит 1 AP")
	eq(_last_log(missed).get("damage", -1), 0, "в журнале 0 урона")

	var strong_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"melee": 2}, ["strong"]
	)
	var strong_state: Dictionary = _combat_state(strong_player, enemy)
	var strong_hit: Dictionary = CombatCore.resolve_melee(strong_state, "player", "enemy_1", _checker_for_dice([10]))
	eq(CombatCore.get_unit(strong_hit, "enemy_1").get("hp", -1), 20 - (base_damage + 1), "strong: +1 к урону ближнего боя")
	var strong_crit: Dictionary = CombatCore.resolve_melee(strong_state, "player", "enemy_1", _checker_for_dice([20]))
	eq(CombatCore.get_unit(strong_crit, "enemy_1").get("hp", -1), 20 - (base_damage + 1) * 2, "крит с strong: двойной урон с поправкой (+1)")

	var weak_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"melee": 2}, ["weak"]
	)
	var weak_state: Dictionary = _combat_state(weak_player, enemy)
	var weak_hit: Dictionary = CombatCore.resolve_melee(weak_state, "player", "enemy_1", _checker_for_dice([10]))
	eq(CombatCore.get_unit(weak_hit, "enemy_1").get("hp", -1), 20 - maxi(1, base_damage - 1), "weak: −1 к урону ближнего боя (не ниже 1)")
	var weak_crit: Dictionary = CombatCore.resolve_melee(weak_state, "player", "enemy_1", _checker_for_dice([20]))
	eq(CombatCore.get_unit(weak_crit, "enemy_1").get("hp", -1), 20 - maxi(1, base_damage - 1) * 2, "крит с weak: двойной урон с поправкой (−1)")

	var critical_melee: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"melee": 10}
	)
	var critical_state: Dictionary = _combat_state(critical_melee, enemy)
	var crit_failed: Dictionary = CombatCore.resolve_melee(critical_state, "player", "enemy_1", _checker_for_dice([1]))
	eq(CombatCore.get_unit(crit_failed, "enemy_1").get("hp", -1), 20, "крит. провал ближнего боя — 0 урона")
	eq(CombatCore.get_unit(crit_failed, "player").get("jammed", true), false, "крит. провал ближнего боя не клинит оружие")
	eq(CombatCore.get_unit(crit_failed, "player").get("ap", -1), 1, "крит. провал ближнего боя тратит 1 AP")
	eq(_last_log(crit_failed).get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "крит. провал ближнего боя")

	var diagonal_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 3), 20, "")
	var diagonal_state: Dictionary = _combat_state(player, diagonal_enemy)
	var diagonal_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_melee(diagonal_state, "player", "enemy_1", diagonal_check["fn"]),
		diagonal_state,
		"по диагонали ближний бой недоступен"
	)
	eq((diagonal_check["box"] as Dictionary)["calls"], 0, "диагональный ближний бой не вызывает проверку")

	var far_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(4, 2), 20, "")
	var far_state: Dictionary = _combat_state(player, far_enemy)
	var far_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_melee(far_state, "player", "enemy_1", far_check["fn"]),
		far_state,
		"ближний бой только на соседней клетке"
	)
	eq((far_check["box"] as Dictionary)["calls"], 0, "дальний ближний бой не вызывает проверку")

	var jammed_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"melee": 2}
	)
	jammed_player["jammed"] = true
	var jammed_state: Dictionary = _combat_state(jammed_player, enemy)
	var melee_with_jam: Dictionary = CombatCore.resolve_melee(jammed_state, "player", "enemy_1", _checker_for_dice([10]))
	eq(CombatCore.get_unit(melee_with_jam, "enemy_1").get("hp", -1), 20 - base_damage, "заклиненное оружие можно использовать в ближнем бою")
	eq(CombatCore.get_unit(melee_with_jam, "player").get("jammed", false), true, "ближний бой не снимает клин")

	var unarmed: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "", {"melee": 10})
	var unarmed_state: Dictionary = _combat_state(unarmed, enemy)
	var unarmed_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_melee(unarmed_state, "player", "enemy_1", unarmed_check["fn"]),
		unarmed_state,
		"без оружия ближний бой недоступен"
	)
	eq((unarmed_check["box"] as Dictionary)["calls"], 0, "ближний бой без оружия не вызывает проверку")


func test_attacks_use_game_check_rng_and_refresh_victory_defeat() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var crit_damage: int = base_damage * 2
	var seed_twenty: int = _seed_for_die(20)

	var game: Variant = GameScript.new()
	game.start_run(seed_twenty)
	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 2), crit_damage, "")
	var state: Dictionary = _combat_state(player, enemy)
	var victory: Dictionary = CombatCore.resolve_shot(state, "player", "enemy_1", false, Callable(game, "check"))
	var victory_log: Dictionary = _last_log(victory)
	eq(victory_log.get("die", 0), 20, "бросок взят из Game.rng (seed на 20)")
	eq(victory_log.get("total", 0), 22, "итог 20 + firearms 2")
	eq(victory_log.get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "Game.check дал крит. успех")
	eq(victory_log.get("damage", 0), crit_damage, "крит нанёс двойной урон")
	eq(victory_log.get("target_hp", -1), 0, "HP цели в журнале = 0")
	eq(CombatCore.get_unit(victory, "enemy_1").get("hp", -1), 0, "враг погиб")
	eq(victory.get("status", ""), CombatCore.STATUS_VICTORY, "гибель всех врагов — победа (refresh_status)")
	eq(CombatCore.active_unit_id(victory), "", "в победе активного юнита нет")
	eq(CombatCore.get_unit(victory, "player").get("ap", -1), 1, "AP атакующего списан до смены статуса")
	game.free()

	# Ближний бой тоже идёт через Game.check (melee).
	var melee_game: Variant = GameScript.new()
	melee_game.start_run(_seed_for_die(10))
	var brawler: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"melee": 2})
	var adjacent: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 20, "")
	var melee_state: Dictionary = _combat_state(brawler, adjacent)
	var melee_result: Dictionary = CombatCore.resolve_melee(
		melee_state, "player", "enemy_1", Callable(melee_game, "check")
	)
	eq(_last_log(melee_result).get("die", 0), 10, "ближний бой берёт бросок из Game.rng")
	eq(_last_log(melee_result).get("total", 0), 12, "melee 2 + бросок 10")
	eq(_last_log(melee_result).get("outcome", -1), SkillCore.Outcome.SUCCESS, "melee через Game.check — успех")
	eq(CombatCore.get_unit(melee_result, "enemy_1").get("hp", -1), 20 - base_damage, "урон ближнего боя через Game.check")
	melee_game.free()

	# Недопустимая атака не трогает RNG: следующий валидный выстрел получает первый бросок seed.
	var rng_game: Variant = GameScript.new()
	rng_game.start_run(seed_twenty)
	var blocked_state: Dictionary = _combat_state(
		player, enemy, [{"cell": Vector2i(3, 2), "cover": "full"}]
	)
	var blocked: Dictionary = CombatCore.resolve_shot(
		blocked_state, "player", "enemy_1", false, Callable(rng_game, "check")
	)
	eq(blocked, blocked_state, "выстрел сквозь full-укрытие отклонён без броска")
	var open_state: Dictionary = _combat_state(player, enemy)
	var after_invalid: Dictionary = CombatCore.resolve_shot(
		open_state, "player", "enemy_1", false, Callable(rng_game, "check")
	)
	eq(_last_log(after_invalid).get("die", 0), 20, "после отклонённой атаки RNG не сдвинулся — выпал первый бросок 20")
	eq(after_invalid.get("status", ""), CombatCore.STATUS_VICTORY, "валидный выстрел после отклонённого убил врага")
	rng_game.free()

	# Атака врага по игроку доводит игрока до 0 HP — поражение.
	var weak_player: Dictionary = _fighter("player", "player", Vector2i(2, 2), base_damage, "wpn_pistol", {"firearms": 2})
	var enemy_shooter: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 2), 6, "wpn_pistol", {"firearms": 2})
	var defeat_state: Dictionary = _combat_state(weak_player, enemy_shooter)
	var enemy_turn: Dictionary = CombatCore.end_turn(defeat_state)
	eq(CombatCore.active_unit_id(enemy_turn), "enemy_1", "ход перешёл врагу")
	var defeat: Dictionary = CombatCore.resolve_shot(
		enemy_turn, "enemy_1", "player", false, _checker_for_dice([10])
	)
	eq(CombatCore.get_unit(defeat, "player").get("hp", -1), 0, "выстрел врага обнулил HP игрока")
	expect(CombatCore.get_unit(defeat, "player").get("hp", -1) >= 0, "HP не уходит в минус")
	eq(defeat.get("status", ""), CombatCore.STATUS_DEFEAT, "HP игрока ≤ 0 — поражение (refresh_status)")
	eq(CombatCore.active_unit_id(defeat), "", "в поражении активного юнита нет")
	var defeat_log: Dictionary = _last_log(defeat)
	eq(defeat_log.get("attacker_id", ""), "enemy_1", "в журнале атакующий враг")
	eq(defeat_log.get("target_id", ""), "player", "в журнале цель — игрок")
	eq(defeat_log.get("damage", 0), base_damage, "урон врага равен урону оружия")
	eq(CombatCore.get_unit(defeat, "enemy_1").get("ap", -1), 1, "враг потратил 1 AP")
