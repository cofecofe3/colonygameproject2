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
	perks: Array = [],
	attributes: Dictionary = {}
) -> Dictionary:
	var unit: Dictionary = _unit(unit_id, team, cell, hp)
	unit["weapon_id"] = weapon_id
	unit["skills"] = skills.duplicate(true)
	unit["perks"] = perks.duplicate()
	unit["attributes"] = attributes.duplicate(true)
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


func _seed_for_dice(targets: Array) -> int:
	for seed_value in range(1, 5000):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		var matched: bool = true
		for target in targets:
			if rng.randi_range(1, 20) != int(target):
				matched = false
				break
		if matched:
			return seed_value
	expect(false, "не найден seed для бросков %s" % str(targets))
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

	# Фланговая позиция не вплотную к цели (вплотную стрельба запрещена, T-011).
	var flank_player: Dictionary = _fighter("player", "player", Vector2i(6, 4), 14, "wpn_pistol", {"firearms": 1})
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

	# id союзника позже "player", чтобы активным был именно игрок.
	var ally: Dictionary = _fighter("player_ally", "player", Vector2i(2, 4), 10, "wpn_pistol", {"firearms": 2})
	var team_state: Dictionary = CombatCore.create_state(
		[player, ally, enemy], [], _catalog()
	)
	var team_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(team_state, "player", "player_ally", false, team_check["fn"]),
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


func test_is_engaged_detects_living_orthogonal_enemies_only() -> void:
	var player: Dictionary = _fighter("player", "player", Vector2i(5, 5), 14, "wpn_pistol", {"firearms": 2})
	for offset in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 5) + offset, 8, "")
		var state: Dictionary = _combat_state(player, enemy)
		expect(CombatCore.is_engaged(state, "player"), "враг %s — игрок в контакте" % offset)
		expect(CombatCore.is_engaged(state, player), "словарь юнита — тоже в контакте")
		expect(CombatCore.is_engaged(state, CombatCore.active_unit(state)), "активный юнит в контакте")
		expect(CombatCore.is_engaged(state, "enemy_1"), "враг тоже в контакте с игроком")

	var diagonal: Dictionary = _combat_state(
		player, _fighter("enemy_1", "enemy", Vector2i(6, 6), 8, "")
	)
	expect(not CombatCore.is_engaged(diagonal, "player"), "диагональ — не контакт")
	expect(not CombatCore.is_engaged(diagonal, "enemy_1"), "диагональ — не контакт для врага")

	var distance_two: Dictionary = _combat_state(
		player, _fighter("enemy_1", "enemy", Vector2i(5, 3), 8, "")
	)
	expect(not CombatCore.is_engaged(distance_two, "player"), "дистанция 2 — не контакт")

	var far_enemy: Dictionary = _fighter("enemy_2", "enemy", Vector2i(10, 10), 8, "")
	var ally: Dictionary = _fighter("player_ally", "player", Vector2i(6, 5), 10, "wpn_pistol", {"firearms": 2})
	var with_ally: Dictionary = CombatCore.create_state([player, ally, far_enemy], [], _catalog())
	expect(not CombatCore.is_engaged(with_ally, "player"), "союзник рядом — не контакт")
	expect(not CombatCore.is_engaged(with_ally, "player_ally"), "союзник не в контакте")

	var dead_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(6, 5), 8, "")
	dead_enemy["hp"] = 0
	var with_dead: Dictionary = CombatCore.create_state([player, dead_enemy, far_enemy], [], _catalog())
	expect(not CombatCore.is_engaged(with_dead, "player"), "мёртвый враг рядом не считается контактом")
	expect(not CombatCore.is_engaged(with_dead, "enemy_1"), "мёртвый юнит не в контакте")

	expect(not CombatCore.is_engaged(with_dead, ""), "пустой id → false")
	expect(not CombatCore.is_engaged(with_dead, "missing"), "неизвестный id → false")
	expect(not CombatCore.is_engaged(with_dead, {}), "пустой словарь → false")
	expect(
		CombatCore.is_engaged(with_dead, {"team": "enemy", "cell": Vector2i(6, 5), "hp": 5}),
		"словарь без id проверяется по team/cell/hp"
	)
	expect(
		not CombatCore.is_engaged(with_dead, {"team": "enemy", "cell": Vector2i(6, 5), "hp": 0}),
		"словарь с hp 0 → false"
	)
	expect(not CombatCore.is_engaged(with_dead, 42), "некорректный тип → false")


func test_engaged_units_cannot_shoot_normal_or_aimed_but_can_melee() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 10, "melee": 2}
	)
	var adjacent: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 20, "wpn_pistol", {"firearms": 10}
	)
	var far_enemy: Dictionary = _fighter("enemy_2", "enemy", Vector2i(6, 2), 20, "")
	var state: Dictionary = CombatCore.create_state([player, adjacent, far_enemy], [], _catalog())
	expect(CombatCore.is_engaged(state, "player"), "враг вплотную — игрок в контакте")
	expect(not CombatCore.can_shoot(state, "player", "enemy_1"), "can_shoot по соседнему врагу — false")
	expect(not CombatCore.can_shoot(state, "player", "enemy_2"), "can_shoot по дальнему врагу в контакте — false")
	expect(not CombatCore.can_shoot(state, "player", "enemy_2", true), "прицельный в контакте — false")

	var check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(state, "player", "enemy_1", false, check["fn"]),
		state,
		"в контакте обычный выстрел по соседнему врагу недоступен"
	)
	eq(
		CombatCore.resolve_shot(state, "player", "enemy_2", false, check["fn"]),
		state,
		"в контакте обычный выстрел по дальнему врагу недоступен"
	)
	eq(
		CombatCore.resolve_shot(state, "player", "enemy_2", true, check["fn"]),
		state,
		"в контакте прицельный выстрел по дальнему врагу недоступен"
	)
	eq(
		CombatCore.resolve_shot(state, "player", "enemy_1", true, check["fn"]),
		state,
		"в контакте прицельный выстрел по соседнему врагу недоступен"
	)
	eq((check["box"] as Dictionary)["calls"], 0, "запрещённые выстрелы в контакте не вызывают проверку")

	var melee: Dictionary = CombatCore.resolve_melee(state, "player", "enemy_1", _checker_for_dice([10]))
	eq(
		CombatCore.get_unit(melee, "enemy_1").get("hp", -1),
		20 - base_damage,
		"в контакте ближний бой доступен и наносит урон"
	)
	eq(CombatCore.get_unit(melee, "player").get("ap", -1), 1, "ближний бой в контакте тратит 1 AP")

	# Враг в контакте тоже не может стрелять (правило одинаково для игрока и врагов).
	var enemy_turn: Dictionary = CombatCore.end_turn(state)
	eq(CombatCore.active_unit_id(enemy_turn), "enemy_1", "ход перешёл врагу")
	expect(CombatCore.is_engaged(enemy_turn, "enemy_1"), "враг в контакте с игроком")
	expect(not CombatCore.can_shoot(enemy_turn, "enemy_1", "player"), "враг в контакте не может стрелять")
	var enemy_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(enemy_turn, "enemy_1", "player", false, enemy_check["fn"]),
		enemy_turn,
		"выстрел врага в контакте отклонён"
	)
	eq(
		CombatCore.resolve_shot(enemy_turn, "enemy_1", "player", true, enemy_check["fn"]),
		enemy_turn,
		"прицельный выстрел врага в контакте отклонён"
	)
	eq((enemy_check["box"] as Dictionary)["calls"], 0, "выстрел врага в контакте не вызывает проверку")

	# Диагональный враг не в контакте — стрельба разрешена.
	var diagonal_state: Dictionary = _combat_state(
		player, _fighter("enemy_1", "enemy", Vector2i(3, 3), 20, "")
	)
	expect(not CombatCore.is_engaged(diagonal_state, "player"), "диагональный враг не в контакте")
	expect(CombatCore.can_shoot(diagonal_state, "player", "enemy_1"), "по диагональному врагу стрелять можно")
	var diagonal_shot: Dictionary = CombatCore.resolve_shot(
		diagonal_state, "player", "enemy_1", false, _checker_for_dice([10])
	)
	eq(
		_last_log(diagonal_shot).get("outcome", -1),
		SkillCore.Outcome.SUCCESS,
		"выстрел по диагональному врагу успешен"
	)
	eq(
		CombatCore.get_unit(diagonal_shot, "enemy_1").get("hp", -1),
		20 - base_damage,
		"урон по диагональному врагу"
	)

	# Мёртвый враг вплотную не блокирует стрельбу.
	var dead_adjacent: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "")
	dead_adjacent["hp"] = 0
	var far_enemy2: Dictionary = _fighter("enemy_2", "enemy", Vector2i(6, 2), 20, "")
	var dead_state: Dictionary = CombatCore.create_state([player, dead_adjacent, far_enemy2], [], _catalog())
	expect(not CombatCore.is_engaged(dead_state, "player"), "мёртвый враг вплотную не считается контактом")
	expect(CombatCore.can_shoot(dead_state, "player", "enemy_2"), "стрельба при мёртвом враге вплотную разрешена")
	var dead_shot: Dictionary = CombatCore.resolve_shot(
		dead_state, "player", "enemy_2", false, _checker_for_dice([10])
	)
	eq(
		_last_log(dead_shot).get("outcome", -1),
		SkillCore.Outcome.SUCCESS,
		"выстрел при мёртвом враге вплотную успешен"
	)

	# Союзник вплотную не блокирует стрельбу.
	var ally_adjacent: Dictionary = _fighter("player_ally", "player", Vector2i(3, 2), 10, "wpn_pistol", {"firearms": 2})
	var ally_state: Dictionary = CombatCore.create_state([player, ally_adjacent, far_enemy], [], _catalog())
	expect(not CombatCore.is_engaged(ally_state, "player"), "союзник вплотную не считается контактом")
	expect(CombatCore.can_shoot(ally_state, "player", "enemy_2"), "при союзнике вплотную стрельба разрешена")
	var ally_shot: Dictionary = CombatCore.resolve_shot(
		ally_state, "player", "enemy_2", false, _checker_for_dice([10])
	)
	eq(
		_last_log(ally_shot).get("outcome", -1),
		SkillCore.Outcome.SUCCESS,
		"выстрел при союзнике вплотную успешен"
	)


func test_push_moves_adjacent_enemy_away_costs_ap_and_logs_without_damage() -> void:
	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "")
	var state: Dictionary = _combat_state(player, enemy)
	expect(CombatCore.can_push(state, "player", "enemy_1"), "толчок соседнего врага доступен")

	var pushed: Dictionary = CombatCore.resolve_push(state, "player", "enemy_1", _checker_for_dice([10]))
	var moved_enemy: Dictionary = CombatCore.get_unit(pushed, "enemy_1")
	eq(moved_enemy.get("cell", Vector2i(-1, -1)), Vector2i(4, 2), "враг сдвинут на 1 клетку прямо от толкающего")
	eq(moved_enemy.get("hp", -1), 8, "толчок не наносит урона")
	eq(moved_enemy.get("jammed", true), false, "толчок не меняет клин цели")
	eq(moved_enemy.get("ap", -1), 0, "AP цели не меняются (у врага 0 вне хода)")
	eq(CombatCore.get_unit(pushed, "player").get("ap", -1), 1, "толчок тратит 1 AP")
	eq(CombatCore.get_unit(pushed, "player").get("jammed", true), false, "толчок не клинит оружие")
	eq(pushed.get("active_unit_id", ""), "player", "ход остаётся у толкающего")
	eq(pushed.get("status", ""), CombatCore.STATUS_ONGOING, "бой продолжается")
	eq(CombatCore.unit_at(pushed, Vector2i(3, 2)), {}, "старая клетка цели освободилась")
	eq(String(CombatCore.unit_at(pushed, Vector2i(4, 2)).get("id", "")), "enemy_1", "цель на новой клетке")
	var log_entry: Dictionary = _last_log(pushed)
	eq(log_entry.get("type", ""), "push", "в журнале тип push")
	eq(log_entry.get("attacker_id", ""), "player", "в журнале толкающий")
	eq(log_entry.get("target_id", ""), "enemy_1", "в журнале цель толчка")
	eq(log_entry.get("difficulty", 0), 10, "сложность толчка 10 + min(СИЛ 0, СИЛ 0)")
	eq(log_entry.get("die", 0), 10, "в журнале бросок d20")
	eq(log_entry.get("total", 0), 10, "итог проверки СИЛ")
	eq(log_entry.get("outcome", -1), SkillCore.Outcome.SUCCESS, "успешный исход толчка")
	eq(log_entry.get("success", false), true, "в журнале success=true")
	eq(log_entry.get("from", Vector2i(-1, -1)), Vector2i(3, 2), "в журнале исходная клетка цели")
	eq(log_entry.get("to", Vector2i(-1, -1)), Vector2i(4, 2), "в журнале новая клетка цели")
	eq((pushed.get("log", []) as Array).size(), 1, "одна запись в журнале")
	eq(
		CombatCore.get_unit(state, "enemy_1").get("cell", Vector2i(-1, -1)),
		Vector2i(3, 2),
		"исходное состояние не изменилось (клетка)"
	)
	eq(CombatCore.get_unit(state, "player").get("ap", -1), 2, "исходное состояние не изменилось (AP)")
	eq((state.get("log", []) as Array).size(), 0, "исходный журнал пуст")

	# Сдвиг во все 4 ортогональных направления (С, В, Ю, З).
	for offset in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var center: Vector2i = Vector2i(5, 5)
		var pusher: Dictionary = _fighter("player", "player", center, 14, "wpn_pistol", {"firearms": 2})
		var victim: Dictionary = _fighter("enemy_1", "enemy", center + offset, 8, "")
		var dir_state: Dictionary = _combat_state(pusher, victim)
		var dir_result: Dictionary = CombatCore.resolve_push(
			dir_state, "player", "enemy_1", _checker_for_dice([10])
		)
		eq(
			CombatCore.get_unit(dir_result, "enemy_1").get("cell", Vector2i(-1, -1)),
			center + offset * 2,
			"направление %s: цель сдвинута на клетку дальше" % offset
		)
		eq(CombatCore.get_unit(dir_result, "player").get("ap", -1), 1, "направление %s: 1 AP" % offset)

	# Толчок проверяет только СИЛ: оружие не нужно, клин не мешает.
	var unarmed_jammed: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "", {})
	unarmed_jammed["jammed"] = true
	var unarmed_state: Dictionary = _combat_state(unarmed_jammed, enemy)
	expect(CombatCore.can_push(unarmed_state, "player", "enemy_1"), "толчок доступен без оружия и при клине")
	var unarmed_push: Dictionary = CombatCore.resolve_push(
		unarmed_state, "player", "enemy_1", _checker_for_dice([10])
	)
	eq(
		CombatCore.get_unit(unarmed_push, "enemy_1").get("cell", Vector2i(-1, -1)),
		Vector2i(4, 2),
		"толчок без оружия сдвигает цель"
	)
	eq(CombatCore.get_unit(unarmed_push, "player").get("jammed", false), true, "толчок не снимает клин")

	# Мёртвый юнит не занимает клетку — толчок в неё возможен.
	var corpse: Dictionary = _fighter("enemy_2", "enemy", Vector2i(4, 2), 8, "")
	corpse["hp"] = 0
	var corpse_state: Dictionary = CombatCore.create_state([player, enemy, corpse], [], _catalog())
	expect(CombatCore.can_push(corpse_state, "player", "enemy_1"), "мёртвый юнит не блокирует клетку толчка")
	var corpse_push: Dictionary = CombatCore.resolve_push(
		corpse_state, "player", "enemy_1", _checker_for_dice([10])
	)
	eq(
		CombatCore.get_unit(corpse_push, "enemy_1").get("cell", Vector2i(-1, -1)),
		Vector2i(4, 2),
		"цель сдвинута на клетку с мёртвым юнитом"
	)


func test_push_blocked_when_destination_occupied_obstacle_out_of_bounds_or_not_adjacent() -> void:
	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "")

	# Клетка сдвига занята живым юнитом (врагом или союзником).
	var blocker_enemy: Dictionary = _fighter("enemy_2", "enemy", Vector2i(4, 2), 8, "")
	var occupied_by_enemy: Dictionary = CombatCore.create_state([player, enemy, blocker_enemy], [], _catalog())
	expect(
		not CombatCore.can_push(occupied_by_enemy, "player", "enemy_1"),
		"занятая врагом клетка — толчок недоступен"
	)
	eq(
		CombatCore.resolve_push(occupied_by_enemy, "player", "enemy_1"),
		occupied_by_enemy,
		"толчок в занятую врагом клетку — no-op"
	)
	var blocker_ally: Dictionary = _fighter("player_ally", "player", Vector2i(4, 2), 10, "wpn_pistol", {"firearms": 2})
	var occupied_by_ally: Dictionary = CombatCore.create_state([player, enemy, blocker_ally], [], _catalog())
	expect(
		not CombatCore.can_push(occupied_by_ally, "player", "enemy_1"),
		"занятая союзником клетка — толчок недоступен"
	)
	eq(
		CombatCore.resolve_push(occupied_by_ally, "player", "enemy_1"),
		occupied_by_ally,
		"толчок в занятую союзником клетку — no-op"
	)

	# Клетка сдвига — препятствие любого типа (непроходимо).
	for cover in ["full", "half", "none"]:
		var obstacle_state: Dictionary = _combat_state(
			player, enemy, [{"cell": Vector2i(4, 2), "cover": cover}]
		)
		expect(
			not CombatCore.can_push(obstacle_state, "player", "enemy_1"),
			"препятствие %s — толчок недоступен" % cover
		)
		eq(
			CombatCore.resolve_push(obstacle_state, "player", "enemy_1"),
			obstacle_state,
			"толчок в препятствие %s — no-op" % cover
		)

	# Клетка сдвига за границей сетки (все четыре края).
	var edge_player: Dictionary = _fighter("player", "player", Vector2i(10, 2), 14, "wpn_pistol", {"firearms": 2})
	var edge_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(11, 2), 8, "")
	var edge_state: Dictionary = _combat_state(edge_player, edge_enemy)
	expect(not CombatCore.can_push(edge_state, "player", "enemy_1"), "сдвиг за правый край — недоступен")
	eq(CombatCore.resolve_push(edge_state, "player", "enemy_1"), edge_state, "толчок за правый край — no-op")
	var left_player: Dictionary = _fighter("player", "player", Vector2i(1, 2), 14, "wpn_pistol", {"firearms": 2})
	var left_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(0, 2), 8, "")
	var left_state: Dictionary = _combat_state(left_player, left_enemy)
	eq(CombatCore.resolve_push(left_state, "player", "enemy_1"), left_state, "толчок за левый край — no-op")
	var top_player: Dictionary = _fighter("player", "player", Vector2i(2, 1), 14, "wpn_pistol", {"firearms": 2})
	var top_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(2, 0), 8, "")
	var top_state: Dictionary = _combat_state(top_player, top_enemy)
	eq(CombatCore.resolve_push(top_state, "player", "enemy_1"), top_state, "толчок за верхний край — no-op")
	var bottom_player: Dictionary = _fighter("player", "player", Vector2i(2, 10), 14, "wpn_pistol", {"firearms": 2})
	var bottom_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(2, 11), 8, "")
	var bottom_state: Dictionary = _combat_state(bottom_player, bottom_enemy)
	eq(CombatCore.resolve_push(bottom_state, "player", "enemy_1"), bottom_state, "толчок за нижний край — no-op")

	# Цель не в контакте: далеко, по диагонали, союзник, мёртвый, сам толкающий, неизвестный.
	var far_state: Dictionary = _combat_state(
		player, _fighter("enemy_1", "enemy", Vector2i(4, 2), 8, "")
	)
	expect(not CombatCore.can_push(far_state, "player", "enemy_1"), "цель на дистанции 2 — недоступна")
	eq(CombatCore.resolve_push(far_state, "player", "enemy_1"), far_state, "толчок дальней цели — no-op")

	var diagonal_state: Dictionary = _combat_state(
		player, _fighter("enemy_1", "enemy", Vector2i(3, 3), 8, "")
	)
	expect(not CombatCore.can_push(diagonal_state, "player", "enemy_1"), "диагональная цель — недоступна")
	eq(CombatCore.resolve_push(diagonal_state, "player", "enemy_1"), diagonal_state, "толчок по диагонали — no-op")

	var ally_target: Dictionary = _fighter("player_ally", "player", Vector2i(3, 2), 10, "wpn_pistol", {"firearms": 2})
	var ally_state: Dictionary = CombatCore.create_state(
		[player, ally_target, _fighter("enemy_1", "enemy", Vector2i(8, 8), 8, "")], [], _catalog()
	)
	expect(not CombatCore.can_push(ally_state, "player", "player_ally"), "толчок союзника — недоступен")
	eq(CombatCore.resolve_push(ally_state, "player", "player_ally"), ally_state, "толчок союзника — no-op")

	var dead_target: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "")
	dead_target["hp"] = 0
	var dead_state: Dictionary = CombatCore.create_state(
		[player, dead_target, _fighter("enemy_2", "enemy", Vector2i(8, 8), 8, "")], [], _catalog()
	)
	expect(not CombatCore.can_push(dead_state, "player", "enemy_1"), "толчок мёртвого врага — недоступен")
	eq(CombatCore.resolve_push(dead_state, "player", "enemy_1"), dead_state, "толчок мёртвого врага — no-op")

	var base_state: Dictionary = _combat_state(player, enemy)
	expect(not CombatCore.can_push(base_state, "player", "player"), "толчок себя — недоступен")
	eq(CombatCore.resolve_push(base_state, "player", "player"), base_state, "толчок себя — no-op")
	expect(not CombatCore.can_push(base_state, "player", "missing"), "толчок неизвестной цели — недоступен")
	eq(CombatCore.resolve_push(base_state, "player", "missing"), base_state, "толчок неизвестной цели — no-op")

	# Нет AP: два перемещения к врагу, затем толчок недоступен.
	var far_pusher: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var wait_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 5), 8, "")
	var ap_state: Dictionary = _combat_state(far_pusher, wait_enemy)
	ap_state = CombatCore.move_unit(ap_state, "player", Vector2i(4, 2))
	ap_state = CombatCore.move_unit(ap_state, "player", Vector2i(4, 5))
	eq(CombatCore.get_unit(ap_state, "player").get("cell", Vector2i(-1, -1)), Vector2i(4, 5), "игрок подошёл вплотную к врагу")
	eq(CombatCore.get_unit(ap_state, "player").get("ap", -1), 0, "AP игрока закончились")
	expect(CombatCore.is_engaged(ap_state, "player"), "игрок в контакте с врагом")
	expect(not CombatCore.can_push(ap_state, "player", "enemy_1"), "без AP толчок недоступен")
	eq(CombatCore.resolve_push(ap_state, "player", "enemy_1"), ap_state, "толчок без AP — no-op")

	# Чужой ход: игрок не может толкать.
	var enemy_turn: Dictionary = CombatCore.end_turn(base_state)
	eq(CombatCore.active_unit_id(enemy_turn), "enemy_1", "ход перешёл врагу")
	expect(not CombatCore.can_push(enemy_turn, "player", "enemy_1"), "не в свой ход толчок недоступен")
	eq(CombatCore.resolve_push(enemy_turn, "player", "enemy_1"), enemy_turn, "толчок не в свой ход — no-op")

	# Терминальный статус (победа): толчок недоступен.
	var dead_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "")
	dead_enemy["hp"] = 0
	var victory_state: Dictionary = _combat_state(player, dead_enemy)
	eq(victory_state.get("status", ""), CombatCore.STATUS_VICTORY, "состояние победы")
	expect(not CombatCore.can_push(victory_state, "player", "enemy_1"), "в победе толчок недоступен")
	eq(CombatCore.resolve_push(victory_state, "player", "enemy_1"), victory_state, "толчок в терминальном статусе — no-op")


func test_shooting_allowed_after_push_when_no_adjacent_enemies_remain() -> void:
	var base_damage: int = int((_weapons()["wpn_pistol"] as Dictionary).get("damage", 0))
	var player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 14, "wpn_pistol", {"firearms": 2})
	var adjacent: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 20, "")
	var far_enemy: Dictionary = _fighter("enemy_2", "enemy", Vector2i(6, 2), 20, "")
	var state: Dictionary = CombatCore.create_state([player, adjacent, far_enemy], [], _catalog())
	expect(not CombatCore.can_shoot(state, "player", "enemy_2"), "до толчка стрельба запрещена")

	var pushed: Dictionary = CombatCore.resolve_push(
		state, "player", "enemy_1", _checker_for_dice([10])
	)
	eq(CombatCore.get_unit(pushed, "enemy_1").get("cell", Vector2i(-1, -1)), Vector2i(4, 2), "враг оттолкнут на (4,2)")
	eq(CombatCore.get_unit(pushed, "player").get("ap", -1), 1, "после толчка осталось 1 AP")
	expect(not CombatCore.is_engaged(pushed, "player"), "после толчка рядом врагов нет")
	expect(CombatCore.can_shoot(pushed, "player", "enemy_1"), "после толчка можно стрелять в оттолкнутого врага")
	expect(CombatCore.can_shoot(pushed, "player", "enemy_2"), "после толчка можно стрелять в дальнего врага")
	expect(
		not CombatCore.can_shoot(pushed, "player", "enemy_2", true),
		"прицельный после толчка недоступен: осталось 1 AP"
	)
	var aimed_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(pushed, "player", "enemy_2", true, aimed_check["fn"]),
		pushed,
		"прицельный выстрел после толчка недоступен (1 AP)"
	)
	eq((aimed_check["box"] as Dictionary)["calls"], 0, "прицельный без 2 AP не вызывает проверку")

	var shot_far: Dictionary = CombatCore.resolve_shot(pushed, "player", "enemy_2", false, _checker_for_dice([10]))
	eq(_last_log(shot_far).get("type", ""), "shot", "после толчка выстрел записан в журнал")
	eq(_last_log(shot_far).get("target_id", ""), "enemy_2", "выстрел по дальнему врагу")
	eq(_last_log(shot_far).get("outcome", -1), SkillCore.Outcome.SUCCESS, "выстрел после толчка успешен")
	eq(CombatCore.get_unit(shot_far, "enemy_2").get("hp", -1), 20 - base_damage, "урон выстрела после толчка")
	eq(CombatCore.get_unit(shot_far, "player").get("ap", -1), 0, "выстрел потратил оставшееся AP")

	var shot_pushed: Dictionary = CombatCore.resolve_shot(pushed, "player", "enemy_1", false, _checker_for_dice([10]))
	eq(_last_log(shot_pushed).get("outcome", -1), SkillCore.Outcome.SUCCESS, "выстрел в оттолкнутого врага успешен")
	eq(CombatCore.get_unit(shot_pushed, "enemy_1").get("hp", -1), 20 - base_damage, "урон оттолкнутому врагу")

	# Если рядом остался другой враг, стрельба по-прежнему запрещена.
	var second: Dictionary = _fighter("enemy_2", "enemy", Vector2i(2, 3), 20, "")
	var two_adjacent: Dictionary = CombatCore.create_state([player, adjacent, second], [], _catalog())
	var pushed_one: Dictionary = CombatCore.resolve_push(
		two_adjacent, "player", "enemy_1", _checker_for_dice([10])
	)
	eq(CombatCore.get_unit(pushed_one, "enemy_1").get("cell", Vector2i(-1, -1)), Vector2i(4, 2), "первый враг оттолкнут")
	expect(CombatCore.is_engaged(pushed_one, "player"), "второй враг рядом — всё ещё контакт")
	expect(not CombatCore.can_shoot(pushed_one, "player", "enemy_2"), "при втором враге рядом стрельба запрещена")
	var still_engaged_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_shot(pushed_one, "player", "enemy_2", false, still_engaged_check["fn"]),
		pushed_one,
		"выстрел при оставшемся соседнем враге отклонён"
	)
	eq((still_engaged_check["box"] as Dictionary)["calls"], 0, "запрещённый выстрел не вызывает проверку")

	# Враг в свой ход толкает игрока и с оставшимся AP стреляет в него.
	var enemy_player: Dictionary = _fighter("player", "player", Vector2i(2, 2), 20, "wpn_pistol", {"firearms": 2})
	var enemy_pusher: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 6, "wpn_pistol", {"firearms": 2})
	var enemy_state: Dictionary = _combat_state(enemy_player, enemy_pusher)
	var enemy_turn: Dictionary = CombatCore.end_turn(enemy_state)
	eq(CombatCore.active_unit_id(enemy_turn), "enemy_1", "ход у врага")
	expect(CombatCore.can_push(enemy_turn, "enemy_1", "player"), "враг может толкнуть игрока")
	var enemy_pushed: Dictionary = CombatCore.resolve_push(
		enemy_turn, "enemy_1", "player", _checker_for_dice([10])
	)
	eq(
		CombatCore.get_unit(enemy_pushed, "player").get("cell", Vector2i(-1, -1)),
		Vector2i(1, 2),
		"игрок сдвинут от врага"
	)
	eq(CombatCore.get_unit(enemy_pushed, "enemy_1").get("ap", -1), 1, "враг потратил 1 AP на толчок")
	eq(CombatCore.get_unit(enemy_pushed, "player").get("hp", -1), 20, "толчок не нанёс урона")
	expect(not CombatCore.is_engaged(enemy_pushed, "enemy_1"), "после толчка враг не в контакте")
	expect(CombatCore.can_shoot(enemy_pushed, "enemy_1", "player"), "враг может стрелять после толчка")
	var enemy_shot: Dictionary = CombatCore.resolve_shot(
		enemy_pushed, "enemy_1", "player", false, _checker_for_dice([10])
	)
	eq(_last_log(enemy_shot).get("type", ""), "shot", "выстрел врага после толчка записан")
	eq(_last_log(enemy_shot).get("outcome", -1), SkillCore.Outcome.SUCCESS, "выстрел врага после толчка успешен")
	eq(
		CombatCore.get_unit(enemy_shot, "player").get("hp", -1),
		20 - base_damage,
		"игрок получил урон после выстрела врага"
	)
	eq(CombatCore.get_unit(enemy_shot, "enemy_1").get("ap", -1), 0, "враг потратил оставшееся AP")

	# Запрещённый из-за контакта выстрел не расходует RNG: толчок и выстрел получают
	# первые два броска seed (20, 20).
	var seed_twenties: int = _seed_for_dice([20, 20])
	var game: Variant = GameScript.new()
	game.start_run(seed_twenties)
	var rng_state: Dictionary = CombatCore.create_state([player, adjacent, far_enemy], [], _catalog())
	var rng_blocked: Dictionary = CombatCore.resolve_shot(
		rng_state, "player", "enemy_2", false, Callable(game, "check")
	)
	eq(rng_blocked, rng_state, "выстрел в контакте отклонён без броска")
	var rng_pushed: Dictionary = CombatCore.resolve_push(
		rng_state, "player", "enemy_1", Callable(game, "check")
	)
	eq(_last_log(rng_pushed).get("die", 0), 20, "толчок получил первый бросок seed — 20")
	var rng_shot: Dictionary = CombatCore.resolve_shot(
		rng_pushed, "player", "enemy_2", false, Callable(game, "check")
	)
	eq(_last_log(rng_shot).get("die", 0), 20, "после отклонённого выстрела и толчка RNG не сдвинулся — выпал второй 20")
	eq(
		_last_log(rng_shot).get("outcome", -1),
		SkillCore.Outcome.CRITICAL_SUCCESS,
		"крит после толчка через Game.check"
	)
	game.free()


func test_push_chance_scales_with_strength_floor_and_perks() -> void:
	# Равная СИЛ 3 против 3: DC 13, итог d20 + 3; успех с 10, провал с 9.
	var equal_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"strength": 3}
	)
	var equal_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "", {}, [], {"strength": 3}
	)
	var equal_state: Dictionary = _combat_state(equal_player, equal_enemy)
	var equal_success: Dictionary = CombatCore.resolve_push(
		equal_state, "player", "enemy_1", _checker_for_dice([10])
	)
	eq(
		CombatCore.get_unit(equal_success, "enemy_1").get("cell", Vector2i(-1, -1)),
		Vector2i(4, 2),
		"СИЛ 3 против 3: бросок 10 сдвигает цель"
	)
	var success_log: Dictionary = _last_log(equal_success)
	eq(success_log.get("type", ""), "push", "тип записи push")
	eq(success_log.get("difficulty", 0), 13, "сложность 10 + min(СИЛ 3, СИЛ 3) = 13")
	eq(success_log.get("die", 0), 10, "в журнале бросок 10")
	eq(success_log.get("total", 0), 13, "итог 10 + СИЛ 3 = 13")
	eq(success_log.get("outcome", -1), SkillCore.Outcome.SUCCESS, "исход success")
	eq(success_log.get("success", false), true, "success=true")

	var equal_fail: Dictionary = CombatCore.resolve_push(
		equal_state, "player", "enemy_1", _checker_for_dice([9])
	)
	eq(
		CombatCore.get_unit(equal_fail, "enemy_1").get("cell", Vector2i(-1, -1)),
		Vector2i(3, 2),
		"СИЛ 3 против 3: бросок 9 оставляет цель на месте"
	)
	eq(CombatCore.get_unit(equal_fail, "player").get("ap", -1), 1, "провал толчка всё равно тратит 1 AP")
	eq(CombatCore.get_unit(equal_fail, "enemy_1").get("hp", -1), 8, "провал толчка не наносит урона")
	eq(CombatCore.get_unit(equal_fail, "enemy_1").get("jammed", true), false, "провал толчка не клинит")
	var fail_log: Dictionary = _last_log(equal_fail)
	eq(fail_log.get("type", ""), "push", "провал тоже пишется как push")
	eq(fail_log.get("difficulty", 0), 13, "сложность провала та же")
	eq(fail_log.get("die", 0), 9, "в журнале бросок 9")
	eq(fail_log.get("total", 0), 12, "итог 9 + 3 = 12")
	eq(fail_log.get("outcome", -1), SkillCore.Outcome.FAILURE, "исход failure")
	eq(fail_log.get("success", true), false, "success=false")
	eq(fail_log.get("from", Vector2i(-1, -1)), Vector2i(3, 2), "from — клетка цели")
	eq(fail_log.get("to", Vector2i(-1, -1)), Vector2i(3, 2), "to совпадает с from при провале")
	eq((equal_fail.get("log", []) as Array).size(), 1, "одна запись push, без автоатаки")

	# Крит. провал толчка: цель на месте, AP потрачено, без клина и урона.
	var crit_fail: Dictionary = CombatCore.resolve_push(
		equal_state, "player", "enemy_1", _checker_for_dice([1])
	)
	eq(_last_log(crit_fail).get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "натуральная 1 — крит. провал толчка")
	eq(_last_log(crit_fail).get("success", true), false, "крит. провал не сдвигает цель")
	eq(CombatCore.get_unit(crit_fail, "player").get("ap", -1), 1, "крит. провал тратит 1 AP")
	eq(CombatCore.get_unit(crit_fail, "enemy_1").get("cell", Vector2i(-1, -1)), Vector2i(3, 2), "цель осталась на месте")
	eq(CombatCore.get_unit(crit_fail, "enemy_1").get("jammed", true), false, "крит. провал толчка не клинит")

	# Превосходство в СИЛ повышает шанс на 5% за очко: 4 против 3 — 12 успехов из 20 (60%).
	var strong_pusher: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"strength": 4}
	)
	eq(
		_count_push_successes(strong_pusher, equal_enemy),
		12,
		"СИЛ 4 против 3: 12 успешных d20 из 20 (60%)"
	)
	# При равной СИЛ — 11 из 20 (55%).
	eq(
		_count_push_successes(equal_player, equal_enemy),
		11,
		"СИЛ 3 против 3: 11 успешных d20 из 20 (55%)"
	)
	# Слабее цели: шанс не падает ниже 50% (1 против 5 — 11 из 20, 55%).
	var weak_pusher: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"strength": 1}
	)
	var strong_target: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "", {}, [], {"strength": 5}
	)
	eq(
		_count_push_successes(weak_pusher, strong_target),
		11,
		"СИЛ 1 против 5: 11 успешных d20 из 20 (55%, не ниже 50%)"
	)
	# strong/weak меняют эффективную СИЛ и бонус проверки.
	var strong_perk_pusher: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, ["strong"], {"strength": 3}
	)
	eq(
		_count_push_successes(strong_perk_pusher, equal_enemy),
		13,
		"strong: эффективная СИЛ 5, 13 успешных d20 из 20 (65%)"
	)
	eq(
		_count_push_successes(equal_player, strong_target),
		11,
		"цель с большей СИЛ не снижает шанс ниже 50% (11 из 20)"
	)
	var weak_perk_pusher: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, ["weak"], {"strength": 3}
	)
	eq(
		_count_push_successes(weak_perk_pusher, equal_enemy),
		11,
		"weak: эффективная СИЛ 1, 11 успешных d20 из 20 (55%)"
	)
	var weak_target: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "", {}, ["weak"], {"strength": 3}
	)
	eq(
		_count_push_successes(equal_player, weak_target),
		13,
		"цель с weak: эффективная СИЛ 1, 13 успешных d20 из 20 (65%)"
	)
	# unlucky: −1 к броску и крит. провал на 1–2, но не ниже 50% (10 из 20).
	var unlucky_pusher: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, ["unlucky"], {"strength": 3}
	)
	eq(
		_count_push_successes(unlucky_pusher, equal_enemy),
		10,
		"unlucky при равной СИЛ: ровно 10 успехов из 20 (50%)"
	)
	# Без check_fn валидный толчок — no-op без траты AP.
	eq(
		CombatCore.resolve_push(equal_state, "player", "enemy_1"),
		equal_state,
		"валидный толчок без check_fn — no-op"
	)


func test_disengage_auto_attack_dodge_and_weak_damage() -> void:
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"agility": 3}
	)
	var enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"agility": 3}
	)
	var state: Dictionary = _combat_state(player, enemy)
	eq(
		CombatCore.move_unit(state, "player", Vector2i(2, 4)),
		state,
		"побег из контакта без check_fn — no-op"
	)

	# Уклонение: d20 10 + ЛВК 3 = 13 против DC 10 + min(ЛВК 3, ЛВК 3) = 13.
	var dodged: Dictionary = CombatCore.move_unit(
		state, "player", Vector2i(2, 4), _checker_for_dice([10])
	)
	eq(CombatCore.get_unit(dodged, "player").get("cell", Vector2i(-1, -1)), Vector2i(2, 4), "игрок отошёл на (2,4)")
	eq(CombatCore.get_unit(dodged, "player").get("ap", -1), 1, "перемещение тратит 1 AP")
	eq(CombatCore.get_unit(dodged, "player").get("hp", -1), 14, "успешное уклонение: урона нет")
	eq(CombatCore.get_unit(dodged, "enemy_1").get("hp", -1), 8, "автоатака не меняет HP атакующего")
	eq(CombatCore.get_unit(dodged, "enemy_1").get("ap", -1), 0, "автоатака не тратит AP атакующего")
	eq((dodged.get("log", []) as Array).size(), 2, "в журнале move и auto_attack")
	var entries: Array = dodged.get("log", [])
	eq((entries[0] as Dictionary).get("type", ""), "move", "сначала запись move")
	var dodge_log: Dictionary = _last_log(dodged)
	eq(dodge_log.get("type", ""), "auto_attack", "затем запись auto_attack")
	eq(dodge_log.get("attacker_id", ""), "enemy_1", "атакует враг из контакта")
	eq(dodge_log.get("target_id", ""), "player", "цель автоатаки — беглец")
	eq(dodge_log.get("weapon_id", ""), "wpn_carbine", "в журнале оружие атакующего")
	eq(dodge_log.get("difficulty", 0), 13, "сложность уклонения 10 + min(ЛВК 3, ЛВК 3)")
	eq(dodge_log.get("die", 0), 10, "в журнале бросок d20")
	eq(dodge_log.get("total", 0), 13, "итог 10 + ЛВК 3 = 13")
	eq(dodge_log.get("outcome", -1), SkillCore.Outcome.SUCCESS, "исход уклонения success")
	eq(dodge_log.get("dodged", false), true, "dodged=true")
	eq(dodge_log.get("damage", -1), 0, "урон 0")
	eq(dodge_log.get("target_hp", -1), 14, "HP цели не изменилось")

	# Провал уклонения: слабый урон — половина ближнего урона оружия (4 → 2).
	var hit: Dictionary = CombatCore.move_unit(
		state, "player", Vector2i(2, 4), _checker_for_dice([9])
	)
	eq(CombatCore.get_unit(hit, "player").get("hp", -1), 12, "провал уклонения: 4 / 2 = 2 урона")
	var hit_log: Dictionary = _last_log(hit)
	eq(hit_log.get("type", ""), "auto_attack", "запись auto_attack")
	eq(hit_log.get("outcome", -1), SkillCore.Outcome.FAILURE, "исход failure")
	eq(hit_log.get("dodged", true), false, "dodged=false")
	eq(hit_log.get("damage", -1), 2, "слабый урон 2")
	eq(hit_log.get("target_hp", -1), 12, "в журнале остаток HP")
	eq(CombatCore.get_unit(state, "player").get("hp", -1), 14, "исходное состояние не изменилось")

	# Крит. успех уклоняется, крит. провал получает слабый урон.
	var crit_dodge: Dictionary = CombatCore.move_unit(
		state, "player", Vector2i(2, 4), _checker_for_dice([20])
	)
	eq(_last_log(crit_dodge).get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "натуральная 20 — крит. уклонение")
	eq(CombatCore.get_unit(crit_dodge, "player").get("hp", -1), 14, "крит. уклонение без урона")
	var crit_hit: Dictionary = CombatCore.move_unit(
		state, "player", Vector2i(2, 4), _checker_for_dice([1])
	)
	eq(_last_log(crit_hit).get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "натуральная 1 — крит. провал уклонения")
	eq(CombatCore.get_unit(crit_hit, "player").get("hp", -1), 12, "крит. провал уклонения получает слабый урон")

	# Слабый урон учитывает strong/weak атакующего и округляется вниз (минимум 1).
	var plain_pistol_state: Dictionary = _combat_state(
		_fighter("player", "player", Vector2i(2, 2), 14, "", {}, [], {"agility": 3}),
		_fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_pistol", {}, [], {"agility": 3})
	)
	var plain_hit: Dictionary = CombatCore.move_unit(
		plain_pistol_state, "player", Vector2i(2, 4), _checker_for_dice([9])
	)
	eq(CombatCore.get_unit(plain_hit, "player").get("hp", -1), 13, "пистолет 3: floor(3 / 2) = 1 урон")

	var strong_pistol_state: Dictionary = _combat_state(
		_fighter("player", "player", Vector2i(2, 2), 14, "", {}, [], {"agility": 3}),
		_fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_pistol", {}, ["strong"], {"agility": 3})
	)
	var strong_hit: Dictionary = CombatCore.move_unit(
		strong_pistol_state, "player", Vector2i(2, 4), _checker_for_dice([9])
	)
	eq(CombatCore.get_unit(strong_hit, "player").get("hp", -1), 12, "strong: пистолет (3 + 1) / 2 = 2 урона")

	var weak_carbine_state: Dictionary = _combat_state(
		_fighter("player", "player", Vector2i(2, 2), 14, "", {}, [], {"agility": 3}),
		_fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, ["weak"], {"agility": 3})
	)
	var weak_hit: Dictionary = CombatCore.move_unit(
		weak_carbine_state, "player", Vector2i(2, 4), _checker_for_dice([9])
	)
	eq(CombatCore.get_unit(weak_hit, "player").get("hp", -1), 13, "weak: карабин (4 − 1) / 2 = 1 урон")


func test_dodge_chance_scales_with_agility_floor_and_perks() -> void:
	# Быстрее атакующего: ЛВК 4 против 2 → DC 12, d20 8 + 4 = 12 — уклонение.
	var fast_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "", {}, [], {"agility": 4}
	)
	var slow_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"agility": 2}
	)
	var fast_state: Dictionary = _combat_state(fast_player, slow_enemy)
	var fast_dodge: Dictionary = CombatCore.move_unit(
		fast_state, "player", Vector2i(2, 4), _checker_for_dice([8])
	)
	eq(_last_log(fast_dodge).get("difficulty", 0), 12, "ЛВК 4 против 2: сложность 10 + min(4, 2) = 12")
	eq(_last_log(fast_dodge).get("dodged", false), true, "d20 8 + ЛВК 4 = 12 — уклонение")
	var fast_fail: Dictionary = CombatCore.move_unit(
		fast_state, "player", Vector2i(2, 4), _checker_for_dice([7])
	)
	eq(_last_log(fast_fail).get("dodged", true), false, "d20 7 + ЛВК 4 = 11 — провал уклонения")
	eq(
		_count_dodge_successes(fast_player, slow_enemy),
		13,
		"ЛВК 4 против 2: 13 успешных d20 из 20 (65%)"
	)

	# Медленнее атакующего: шанс не опускается ниже 50% (ЛВК 1 против 5 — 11 из 20, 55%).
	var slow_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "", {}, [], {"agility": 1}
	)
	var fast_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"agility": 5}
	)
	var slow_state: Dictionary = _combat_state(slow_player, fast_enemy)
	var slow_dodge: Dictionary = CombatCore.move_unit(
		slow_state, "player", Vector2i(2, 4), _checker_for_dice([10])
	)
	eq(_last_log(slow_dodge).get("difficulty", 0), 11, "ЛВК 1 против 5: сложность 10 + min(1, 5) = 11")
	eq(_last_log(slow_dodge).get("dodged", false), true, "d20 10 + ЛВК 1 = 11 — уклонение (нижняя граница)")
	var slow_fail: Dictionary = CombatCore.move_unit(
		slow_state, "player", Vector2i(2, 4), _checker_for_dice([9])
	)
	eq(_last_log(slow_fail).get("dodged", true), false, "d20 9 + ЛВК 1 = 10 — провал")
	eq(
		_count_dodge_successes(slow_player, fast_enemy),
		11,
		"ЛВК 1 против 5: 11 успешных d20 из 20 (55%, не ниже 50%)"
	)

	# unlucky при равной ЛВК: 50% (10 из 20), lucky: 60% (12 из 20).
	var equal_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"agility": 3}
	)
	var unlucky_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "", {}, ["unlucky"], {"agility": 3}
	)
	var unlucky_state: Dictionary = _combat_state(unlucky_player, equal_enemy)
	var unlucky_fail: Dictionary = CombatCore.move_unit(
		unlucky_state, "player", Vector2i(2, 4), _checker_for_dice([10])
	)
	eq(_last_log(unlucky_fail).get("outcome", -1), SkillCore.Outcome.FAILURE, "unlucky: d20 10 + 3 − 1 = 12 < 13 — провал")
	var unlucky_dodge: Dictionary = CombatCore.move_unit(
		unlucky_state, "player", Vector2i(2, 4), _checker_for_dice([11])
	)
	eq(_last_log(unlucky_dodge).get("outcome", -1), SkillCore.Outcome.SUCCESS, "unlucky: d20 11 + 3 − 1 = 13 — уклонение")
	eq(
		_count_dodge_successes(unlucky_player, equal_enemy),
		10,
		"unlucky при равной ЛВК: ровно 10 успехов из 20 (50%)"
	)

	var lucky_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "", {}, ["lucky"], {"agility": 3}
	)
	var lucky_state: Dictionary = _combat_state(lucky_player, equal_enemy)
	var lucky_dodge: Dictionary = CombatCore.move_unit(
		lucky_state, "player", Vector2i(2, 4), _checker_for_dice([9])
	)
	eq(_last_log(lucky_dodge).get("outcome", -1), SkillCore.Outcome.SUCCESS, "lucky: d20 9 + 3 + 1 = 13 — уклонение")
	eq(
		_count_dodge_successes(lucky_player, equal_enemy),
		12,
		"lucky при равной ЛВК: 12 успехов из 20 (60%)"
	)


func test_disengage_auto_attack_triggers_only_on_leaving_armed_enemy_contact() -> void:
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"agility": 3}
	)
	# Безоружный враг не автоатакует.
	var unarmed_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "")
	var unarmed_state: Dictionary = _combat_state(player, unarmed_enemy)
	var unarmed_check: Dictionary = _counting_checker()
	var unarmed_move: Dictionary = CombatCore.move_unit(
		unarmed_state, "player", Vector2i(2, 4), unarmed_check["fn"]
	)
	eq((unarmed_check["box"] as Dictionary)["calls"], 0, "безоружный враг не делает автоатаку")
	eq((unarmed_move.get("log", []) as Array).size(), 1, "только запись move")
	eq(CombatCore.get_unit(unarmed_move, "player").get("hp", -1), 14, "HP без изменений")

	# Мёртвый враг рядом не автоатакует.
	var dead_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine")
	dead_enemy["hp"] = 0
	var far_enemy: Dictionary = _fighter("enemy_2", "enemy", Vector2i(9, 9), 8, "")
	var dead_state: Dictionary = CombatCore.create_state([player, dead_enemy, far_enemy], [], _catalog())
	var dead_check: Dictionary = _counting_checker()
	var dead_move: Dictionary = CombatCore.move_unit(
		dead_state, "player", Vector2i(2, 4), dead_check["fn"]
	)
	eq((dead_check["box"] as Dictionary)["calls"], 0, "мёртвый враг не автоатакует")
	eq((dead_move.get("log", []) as Array).size(), 1, "только move при мёртвом враге")

	# Союзник рядом не автоатакует.
	var ally: Dictionary = _fighter("player_ally", "player", Vector2i(3, 2), 10, "wpn_carbine")
	var enemy_far: Dictionary = _fighter("enemy_1", "enemy", Vector2i(9, 9), 8, "")
	var ally_state: Dictionary = CombatCore.create_state([player, ally, enemy_far], [], _catalog())
	var ally_check: Dictionary = _counting_checker()
	var ally_move: Dictionary = CombatCore.move_unit(
		ally_state, "player", Vector2i(2, 4), ally_check["fn"]
	)
	eq((ally_check["box"] as Dictionary)["calls"], 0, "союзник не автоатакует")
	eq((ally_move.get("log", []) as Array).size(), 1, "только move при союзнике")

	# Перемещение с сохранением контакта не вызывает автоатаку.
	var armed_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"agility": 3}
	)
	var contact_state: Dictionary = _combat_state(player, armed_enemy)
	var stay_check: Dictionary = _counting_checker()
	var stay_move: Dictionary = CombatCore.move_unit(
		contact_state, "player", Vector2i(3, 3), stay_check["fn"]
	)
	eq(CombatCore.get_unit(stay_move, "player").get("cell", Vector2i(-1, -1)), Vector2i(3, 3), "игрок остался в контакте (3,3)")
	eq((stay_check["box"] as Dictionary)["calls"], 0, "перемещение внутри контакта не вызывает автоатаку")
	eq((stay_move.get("log", []) as Array).size(), 1, "только move, без auto_attack")

	# Вход в контакт (враг не был соседом в начале хода) не вызывает автоатаку.
	var not_adjacent_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 4), 8, "wpn_carbine", {}, [], {"agility": 3}
	)
	var approach_state: Dictionary = _combat_state(player, not_adjacent_enemy)
	var approach_check: Dictionary = _counting_checker()
	var approach_move: Dictionary = CombatCore.move_unit(
		approach_state, "player", Vector2i(2, 4), approach_check["fn"]
	)
	eq(CombatCore.get_unit(approach_move, "player").get("cell", Vector2i(-1, -1)), Vector2i(2, 4), "игрок подошёл к врагу")
	eq((approach_check["box"] as Dictionary)["calls"], 0, "вход в контакт не вызывает автоатаку")
	eq((approach_move.get("log", []) as Array).size(), 1, "только move при входе в контакт")

	# Толчок не провоцирует автоатаку и позволяет потом уйти без проверки.
	var pusher: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"strength": 3}
	)
	var pushed_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"strength": 3}
	)
	var push_state: Dictionary = _combat_state(pusher, pushed_enemy)
	var pushed: Dictionary = CombatCore.resolve_push(
		push_state, "player", "enemy_1", _checker_for_dice([10])
	)
	eq(CombatCore.get_unit(pushed, "enemy_1").get("cell", Vector2i(-1, -1)), Vector2i(4, 2), "толчок сдвигает вооружённого врага")
	eq((pushed.get("log", []) as Array).size(), 1, "толчок не провоцирует автоатаку")
	eq(CombatCore.get_unit(pushed, "player").get("hp", -1), 14, "толчок не наносит урона")
	expect(not CombatCore.is_engaged(pushed, "player"), "после толчка контакт разорван")
	var away: Dictionary = CombatCore.move_unit(pushed, "player", Vector2i(2, 4))
	eq(CombatCore.get_unit(away, "player").get("cell", Vector2i(-1, -1)), Vector2i(2, 4), "после толчка движение без проверки")
	eq((away.get("log", []) as Array).size(), 2, "move без auto_attack после толчка")


func test_disengage_multiple_attackers_order_and_death_stops_attacks() -> void:
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"agility": 3}
	)
	var enemy_1: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"agility": 3}
	)
	var enemy_2: Dictionary = _fighter(
		"enemy_2", "enemy", Vector2i(2, 3), 8, "wpn_carbine", {}, [], {"agility": 3}
	)
	var two_state: Dictionary = CombatCore.create_state([player, enemy_1, enemy_2], [], _catalog())
	var wrapper_box: Dictionary = {"calls": 0}
	var inner: Callable = _checker_for_dice([9, 10])
	var two_fn: Callable = func(
		actor: Dictionary,
		primary: StringName,
		difficulty: int,
		secondary: StringName,
		extra_modifier: int
	) -> Dictionary:
		wrapper_box["calls"] = int(wrapper_box["calls"]) + 1
		return inner.call(actor, primary, difficulty, secondary, extra_modifier)
	var moved: Dictionary = CombatCore.move_unit(two_state, "player", Vector2i(1, 2), two_fn)
	eq((wrapper_box as Dictionary)["calls"], 2, "две проверки уклонения по числу атакующих")
	eq(CombatCore.get_unit(moved, "player").get("cell", Vector2i(-1, -1)), Vector2i(1, 2), "игрок отошёл от обоих врагов")
	eq(CombatCore.get_unit(moved, "player").get("hp", -1), 12, "попал только первый враг (4 / 2 = 2 урона)")
	var entries: Array = moved.get("log", [])
	eq(entries.size(), 3, "move + две автоатаки")
	eq((entries[0] as Dictionary).get("type", ""), "move", "сначала move")
	eq((entries[1] as Dictionary).get("type", ""), "auto_attack", "первая автоатака")
	eq((entries[1] as Dictionary).get("attacker_id", ""), "enemy_1", "порядок атакующих: enemy_1 первым")
	eq((entries[1] as Dictionary).get("damage", -1), 2, "первая автоатака попала")
	eq((entries[2] as Dictionary).get("type", ""), "auto_attack", "вторая автоатака")
	eq((entries[2] as Dictionary).get("attacker_id", ""), "enemy_2", "затем enemy_2")
	eq((entries[2] as Dictionary).get("damage", -1), 0, "вторая автоатака уклонена")

	# Гибель беглеца прекращает оставшиеся автоатаки и даёт поражение.
	var frail_player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 2, "wpn_pistol", {}, [], {"agility": 3}
	)
	var death_state: Dictionary = CombatCore.create_state([frail_player, enemy_1, enemy_2], [], _catalog())
	var death_box: Dictionary = {"calls": 0}
	var death_inner: Callable = _checker_for_dice([9, 9])
	var death_fn: Callable = func(
		actor: Dictionary,
		primary: StringName,
		difficulty: int,
		secondary: StringName,
		extra_modifier: int
	) -> Dictionary:
		death_box["calls"] = int(death_box["calls"]) + 1
		return death_inner.call(actor, primary, difficulty, secondary, extra_modifier)
	var death_moved: Dictionary = CombatCore.move_unit(
		death_state, "player", Vector2i(1, 2), death_fn
	)
	eq(CombatCore.get_unit(death_moved, "player").get("hp", -1), 0, "первая автоатака убивает игрока")
	eq(death_moved.get("status", ""), CombatCore.STATUS_DEFEAT, "поражение при гибели игрока")
	eq((death_box as Dictionary)["calls"], 1, "после гибели беглеца вторая проверка не вызывается")
	var death_entries: Array = death_moved.get("log", [])
	eq(death_entries.size(), 2, "move + одна автоатака, вторая не проводится")
	eq((death_entries[1] as Dictionary).get("attacker_id", ""), "enemy_1", "атаковал только первый враг")


func test_enemy_disengage_triggers_player_auto_attack_and_can_end_battle() -> void:
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_carbine", {}, [], {"agility": 3}
	)
	var enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_pistol", {}, [], {"agility": 3}
	)
	var state: Dictionary = _combat_state(player, enemy)
	var enemy_turn: Dictionary = CombatCore.end_turn(state)
	eq(CombatCore.active_unit_id(enemy_turn), "enemy_1", "ход врага")
	var enemy_moved: Dictionary = CombatCore.move_unit(
		enemy_turn, "enemy_1", Vector2i(5, 2), _checker_for_dice([9])
	)
	eq(CombatCore.get_unit(enemy_moved, "enemy_1").get("cell", Vector2i(-1, -1)), Vector2i(5, 2), "враг отошёл от игрока")
	eq(CombatCore.get_unit(enemy_moved, "enemy_1").get("hp", -1), 6, "автоатака игрока: 4 / 2 = 2 урона")
	eq(CombatCore.get_unit(enemy_moved, "enemy_1").get("ap", -1), 1, "перемещение врага тратит 1 AP")
	eq(CombatCore.get_unit(enemy_moved, "player").get("ap", -1), 0, "AP игрока вне хода не меняется")
	var log: Dictionary = _last_log(enemy_moved)
	eq(log.get("type", ""), "auto_attack", "запись auto_attack")
	eq(log.get("attacker_id", ""), "player", "автоатакует игрок")
	eq(log.get("target_id", ""), "enemy_1", "цель — беглец-враг")
	eq(log.get("weapon_id", ""), "wpn_carbine", "оружие игрока")
	eq(log.get("damage", -1), 2, "слабый урон 2")
	eq(log.get("target_hp", -1), 6, "остаток HP врага")

	# Гибель врага от автоатаки игрока завершает бой победой.
	var fragile_enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 2, "wpn_pistol", {}, [], {"agility": 3}
	)
	var victory_state: Dictionary = _combat_state(player, fragile_enemy)
	var victory_turn: Dictionary = CombatCore.end_turn(victory_state)
	var victory_move: Dictionary = CombatCore.move_unit(
		victory_turn, "enemy_1", Vector2i(5, 2), _checker_for_dice([9])
	)
	eq(CombatCore.get_unit(victory_move, "enemy_1").get("hp", -1), 0, "враг погиб от автоатаки")
	eq(victory_move.get("status", ""), CombatCore.STATUS_VICTORY, "победа после гибели последнего врага")
	eq(CombatCore.active_unit_id(victory_move), "", "в терминальном статусе нет активного")


func test_disengage_auto_attack_uses_game_check_rng() -> void:
	var player: Dictionary = _fighter(
		"player", "player", Vector2i(2, 2), 14, "wpn_pistol", {}, [], {"agility": 3}
	)
	var enemy: Dictionary = _fighter(
		"enemy_1", "enemy", Vector2i(3, 2), 8, "wpn_carbine", {}, [], {"agility": 3}
	)
	var state: Dictionary = _combat_state(player, enemy)
	var seed_nine: int = _seed_for_die(9)
	var game: Variant = GameScript.new()
	game.start_run(seed_nine)
	var moved: Dictionary = CombatCore.move_unit(
		state, "player", Vector2i(2, 4), Callable(game, "check")
	)
	var entry: Dictionary = _last_log(moved)
	eq(entry.get("type", ""), "auto_attack", "побег через Game.check пишет auto_attack")
	eq(entry.get("die", 0), 9, "первый бросок Game.rng — 9")
	eq(entry.get("outcome", -1), SkillCore.Outcome.FAILURE, "провал уклонения через Game.check")
	eq(CombatCore.get_unit(moved, "player").get("hp", -1), 12, "получен слабый урон 2")
	game.free()


func test_grenade_normalization_availability_and_blast_helpers() -> void:
	eq(CombatCore.GRENADE_AP_COST, 2, "граната стоит 2 AP")
	eq(CombatCore.GRENADE_RANGE, 4, "дальность гранаты 4 клетки")
	eq(CombatCore.GRENADE_RADIUS, 1, "радиус взрыва 1")
	eq(CombatCore.GRENADE_DIFFICULTY, 12, "сложность броска гранаты 12")
	eq(CombatCore.GRENADE_BASE_DAMAGE, 6, "базовый урон гранаты 6")
	eq(
		CombatCore.normalize_unit({"id": "u", "team": "player", "cell": Vector2i(1, 1)}).get("grenades", -1),
		0,
		"по умолчанию гранат 0"
	)
	eq(
		CombatCore.normalize_unit({"id": "u", "team": "player", "cell": Vector2i(1, 1), "grenades": 3}).get("grenades", -1),
		3,
		"grenades читается из данных юнита"
	)
	eq(
		CombatCore.normalize_unit({"id": "u", "team": "player", "cell": Vector2i(1, 1), "grenades": -2}).get("grenades", -1),
		0,
		"отрицательное число гранат нормализуется в 0"
	)

	var player: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 14, 1)
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(4, 2), 8, "")
	var state: Dictionary = _combat_state(player, enemy)
	expect(CombatCore.can_throw_grenade(state, "player", Vector2i(2, 6)), "дистанция 4 — доступно")
	expect(CombatCore.can_throw_grenade(state, "player", Vector2i(5, 3)), "манхэттенская дистанция 4 — доступно")
	expect(not CombatCore.can_throw_grenade(state, "player", Vector2i(2, 7)), "дистанция 5 — недоступно")
	expect(not CombatCore.can_throw_grenade(state, "player", Vector2i(2, 2)), "своя клетка — недоступно")
	expect(not CombatCore.can_throw_grenade(state, "player", Vector2i(-1, 2)), "клетка вне сетки — недоступно")
	expect(CombatCore.can_throw_grenade(state, "player", Vector2i(4, 2)), "клетка с живым врагом — допустимая цель")

	var no_grenades: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 14, 0)
	var empty_state: Dictionary = _combat_state(no_grenades, enemy)
	expect(not CombatCore.can_throw_grenade(empty_state, "player", Vector2i(4, 2)), "без гранат бросок недоступен")

	var ally: Dictionary = _fighter("player_ally", "player", Vector2i(2, 4), 10, "")
	var wall_state: Dictionary = CombatCore.create_state(
		[player, ally, enemy],
		[{"cell": Vector2i(3, 2), "cover": "full"}, {"cell": Vector2i(2, 5), "cover": "half"}],
		_catalog()
	)
	expect(CombatCore.can_throw_grenade(wall_state, "player", Vector2i(4, 2)), "LOS не требуется: цель за full-препятствием доступна")
	expect(CombatCore.can_throw_grenade(wall_state, "player", Vector2i(2, 4)), "клетка с союзником — допустимая цель")
	expect(not CombatCore.can_throw_grenade(wall_state, "player", Vector2i(3, 2)), "клетка-препятствие — недопустимая цель")
	expect(not CombatCore.can_throw_grenade(wall_state, "player", Vector2i(2, 5)), "half-препятствие — тоже недопустимая цель")

	# Не в свой ход: враг с гранатой не может бросать на ходу игрока, игрок — на ходу врага.
	var enemy_grenadier: Dictionary = _grenade_unit("enemy_1", "enemy", Vector2i(4, 2), 8, 1)
	var turn_state: Dictionary = _combat_state(player, enemy_grenadier)
	expect(not CombatCore.can_throw_grenade(turn_state, "enemy_1", Vector2i(2, 2)), "враг не может бросать в ход игрока")
	var enemy_turn: Dictionary = CombatCore.end_turn(turn_state)
	expect(CombatCore.can_throw_grenade(enemy_turn, "enemy_1", Vector2i(2, 2)), "враг может бросать в свой ход")
	expect(not CombatCore.can_throw_grenade(enemy_turn, "player", Vector2i(3, 2)), "игрок не может бросать в ход врага")

	# Мало AP (после перемещения осталось 1), терминальный статус, мёртвый/неизвестный юнит.
	var moved: Dictionary = CombatCore.move_unit(state, "player", Vector2i(2, 3))
	eq(CombatCore.get_unit(moved, "player").get("ap", -1), 1, "после перемещения осталось 1 AP")
	expect(not CombatCore.can_throw_grenade(moved, "player", Vector2i(2, 5)), "при 1 AP граната недоступна")
	expect(not CombatCore.can_throw_grenade(state, "missing", Vector2i(4, 2)), "неизвестный юнит — недоступно")
	var dead_player: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 14, 1)
	dead_player["hp"] = 0
	var defeat_state: Dictionary = CombatCore.create_state(
		[dead_player, _fighter("enemy_1", "enemy", Vector2i(10, 10), 8, "")], [], _catalog()
	)
	expect(not CombatCore.can_throw_grenade(defeat_state, "player", Vector2i(4, 2)), "в поражении бросок недоступен")
	var dead_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(4, 2), 8, "")
	dead_enemy["hp"] = 0
	var victory_state: Dictionary = CombatCore.create_state([player, dead_enemy], [], _catalog())
	expect(not CombatCore.can_throw_grenade(victory_state, "player", Vector2i(4, 2)), "в победе бросок недоступен")

	# В контакте и с заклиненным оружием граната доступна (запрет касается только firearms).
	var engaged_state: Dictionary = CombatCore.create_state(
		[player, _fighter("enemy_1", "enemy", Vector2i(3, 2), 8, "")], [], _catalog()
	)
	expect(CombatCore.is_engaged(engaged_state, "player"), "враг вплотную — контакт")
	expect(CombatCore.can_throw_grenade(engaged_state, "player", Vector2i(3, 2)), "в контакте граната доступна")
	var jammed_unit: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 14, 1)
	jammed_unit["jammed"] = true
	var jammed_state: Dictionary = _combat_state(jammed_unit, enemy)
	expect(CombatCore.can_throw_grenade(jammed_state, "player", Vector2i(4, 2)), "клин оружия не мешает гранате")

	eq(
		CombatCore.grenade_blast_cells(Vector2i(5, 5)),
		[Vector2i(5, 5), Vector2i(5, 4), Vector2i(6, 5), Vector2i(5, 6), Vector2i(4, 5)] as Array[Vector2i],
		"клетки взрыва: центр и соседи С, В, Ю, З"
	)
	eq(
		CombatCore.grenade_blast_cells(Vector2i(0, 0)),
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)] as Array[Vector2i],
		"у края сетки только клетки в границах"
	)
	eq(CombatCore.grenade_blast_cells(Vector2i(-1, 0)), [] as Array[Vector2i], "вне сетки — пусто")

	eq(
		CombatCore.grenade_scatter_cells(state, Vector2i(5, 5)),
		[Vector2i(5, 4), Vector2i(6, 5), Vector2i(5, 6), Vector2i(4, 5)] as Array[Vector2i],
		"порядок разброса С, В, Ю, З"
	)
	var scatter_blockers: Dictionary = CombatCore.create_state(
		[
			player,
			_fighter("enemy_1", "enemy", Vector2i(5, 6), 8, ""),
			_fighter("enemy_2", "enemy", Vector2i(10, 10), 8, ""),
		],
		[{"cell": Vector2i(6, 5), "cover": "full"}],
		_catalog()
	)
	eq(
		CombatCore.grenade_scatter_cells(scatter_blockers, Vector2i(5, 5)),
		[Vector2i(5, 4), Vector2i(5, 5), Vector2i(5, 5), Vector2i(4, 5)] as Array[Vector2i],
		"препятствие и живой юнит оставляют гранату на месте"
	)
	eq(
		CombatCore.grenade_scatter_cells(scatter_blockers, Vector2i(0, 0)),
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, 0)] as Array[Vector2i],
		"выход за край сетки оставляет гранату на месте"
	)
	eq(CombatCore.grenade_scatter_cells(scatter_blockers, Vector2i(-1, 0)), [] as Array[Vector2i], "вне сетки — пусто")
	var dead_blocker: Dictionary = _fighter("enemy_1", "enemy", Vector2i(6, 5), 8, "")
	dead_blocker["hp"] = 0
	var dead_scatter_state: Dictionary = CombatCore.create_state(
		[player, dead_blocker, _fighter("enemy_2", "enemy", Vector2i(10, 10), 8, "")], [], _catalog()
	)
	eq(
		CombatCore.grenade_scatter_cells(dead_scatter_state, Vector2i(5, 5))[1],
		Vector2i(6, 5),
		"мёртвый юнит не блокирует клетку разброса"
	)


func test_grenade_success_crit_success_damage_friendly_fire_and_log() -> void:
	var thrower: Dictionary = _grenade_unit(
		"player", "player", Vector2i(2, 2), 14, 2, {"throwing": 2, "explosives": 2}
	)
	var ally: Dictionary = _fighter("player_ally", "player", Vector2i(3, 2), 10, "")
	var enemy_core: Dictionary = _fighter("enemy_1", "enemy", Vector2i(4, 2), 20, "")
	var enemy_north: Dictionary = _fighter("enemy_2", "enemy", Vector2i(4, 1), 20, "")
	var enemy_south: Dictionary = _fighter("enemy_3", "enemy", Vector2i(4, 3), 20, "")
	var enemy_far: Dictionary = _fighter("enemy_4", "enemy", Vector2i(6, 2), 20, "")
	var state: Dictionary = CombatCore.create_state(
		[thrower, ally, enemy_core, enemy_north, enemy_south, enemy_far], [], _catalog()
	)
	eq(CombatCore.get_unit(state, "player").get("grenades", -1), 2, "гранаты попали в состояние")

	var recorded: Dictionary = {}
	var inner: Callable = _checker_for_dice([10])
	var check_fn: Callable = func(
		actor: Dictionary,
		primary: StringName,
		difficulty: int,
		secondary: StringName,
		extra_modifier: int
	) -> Dictionary:
		recorded["actor"] = actor.duplicate(true)
		recorded["primary"] = primary
		recorded["secondary"] = secondary
		recorded["difficulty"] = difficulty
		recorded["extra_modifier"] = extra_modifier
		return inner.call(actor, primary, difficulty, secondary, extra_modifier)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 12345
	var rng_before: int = rng.state
	var result: Dictionary = CombatCore.resolve_grenade(state, "player", Vector2i(4, 2), check_fn, rng)
	eq(rng.state, rng_before, "успех не трогает RNG разброса")
	eq(recorded.get("primary", &""), &"throwing", "основная проверка — throwing")
	eq(recorded.get("secondary", &""), &"explosives", "вторичная проверка — explosives")
	eq(recorded.get("difficulty", 0), 12, "сложность броска гранаты 12")
	eq(recorded.get("extra_modifier", 1), 0, "ситуативный модификатор 0")
	eq((recorded.get("actor", {}) as Dictionary).get("skills", {}), {"throwing": 2, "explosives": 2}, "в проверку передан актор с навыками")

	eq(CombatCore.get_unit(result, "enemy_1").get("hp", -1), 13, "эпицентр: 6 + floor(2 / 2) = 7 урона")
	eq(CombatCore.get_unit(result, "enemy_2").get("hp", -1), 17, "сосед: floor(7 / 2) = 3 урона")
	eq(CombatCore.get_unit(result, "enemy_3").get("hp", -1), 17, "второй сосед: 3 урона")
	eq(CombatCore.get_unit(result, "player_ally").get("hp", -1), 7, "союзник в радиусе получает половину урона")
	eq(CombatCore.get_unit(result, "enemy_4").get("hp", -1), 20, "дистанция 2 не задета")
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 14, "бросавший на дистанции 2 не задет")
	eq(CombatCore.get_unit(result, "player").get("ap", -1), 0, "бросок тратит 2 AP")
	eq(CombatCore.get_unit(result, "player").get("grenades", -1), 1, "граната расходуется")
	eq(CombatCore.get_unit(result, "player").get("jammed", false), false, "граната не клинит оружие")
	eq(result.get("active_unit_id", ""), "player", "ход остаётся у игрока")
	eq(result.get("status", ""), CombatCore.STATUS_ONGOING, "бой продолжается")

	var entry: Dictionary = _last_log(result)
	eq(entry.get("type", ""), "grenade", "тип записи — grenade")
	eq(entry.get("attacker_id", ""), "player", "в журнале бросавший")
	eq(entry.get("target_cell", Vector2i(-1, -1)), Vector2i(4, 2), "в журнале целевая клетка")
	eq(entry.get("center", Vector2i(-1, -1)), Vector2i(4, 2), "успех: эпицентр в целевой клетке")
	eq(entry.get("scattered", true), false, "успех: scattered=false")
	eq(entry.get("difficulty", 0), 12, "в журнале сложность 12")
	eq(entry.get("die", 0), 10, "в журнале бросок d20")
	eq(entry.get("total", 0), 13, "итог 10 + throwing 2 + floor(explosives 2 / 2) = 13")
	eq(entry.get("outcome", -1), SkillCore.Outcome.SUCCESS, "исход success")
	eq(entry.get("damage", 0), 7, "в журнале полный урон эпицентра")
	var hits: Array = entry.get("hits", [])
	eq(hits.size(), 4, "в радиусе 1 оказались 4 юнита")
	eq((hits[0] as Dictionary).get("unit_id", ""), "player_ally", "порядок hits: союзник-игрок первым")
	eq((hits[0] as Dictionary).get("cell", Vector2i(-1, -1)), Vector2i(3, 2), "клетка союзника в hits")
	eq((hits[0] as Dictionary).get("damage", 0), 3, "урон союзника 3")
	eq((hits[0] as Dictionary).get("hp", -1), 7, "HP союзника после взрыва")
	eq((hits[1] as Dictionary).get("unit_id", ""), "enemy_1", "затем враг enemy_1")
	eq((hits[1] as Dictionary).get("damage", 0), 7, "урон эпицентра 7")
	eq((hits[1] as Dictionary).get("hp", -1), 13, "HP цели после взрыва")
	eq((hits[2] as Dictionary).get("unit_id", ""), "enemy_2", "враги по возрастанию id")
	eq((hits[3] as Dictionary).get("unit_id", ""), "enemy_3", "враги по возрастанию id")
	eq((state.get("log", []) as Array).size(), 0, "журнал входа не изменился")
	eq(CombatCore.get_unit(state, "enemy_1").get("hp", -1), 20, "HP входа не изменилось")
	eq(CombatCore.get_unit(state, "player").get("grenades", -1), 2, "гранаты входа не изменились")

	# Крит. успех: та же целевая клетка и тот же урон (без удвоения), RNG не расходуется.
	var crit_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	crit_rng.seed = 999
	var crit_before: int = crit_rng.state
	var crit: Dictionary = CombatCore.resolve_grenade(state, "player", Vector2i(4, 2), _checker_for_dice([20]), crit_rng)
	var crit_entry: Dictionary = _last_log(crit)
	eq(crit_entry.get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "натуральная 20 — крит. успех")
	eq(crit_entry.get("center", Vector2i(-1, -1)), Vector2i(4, 2), "крит. успех падает в цель")
	eq(crit_entry.get("scattered", true), false, "крит. успех не разбрасывает")
	eq(crit_entry.get("damage", 0), 7, "крит. успех не удваивает урон гранаты")
	eq(CombatCore.get_unit(crit, "enemy_1").get("hp", -1), 13, "урон крит. успеха как у успеха")
	eq(crit_rng.state, crit_before, "крит. успех не трогает RNG")

	# Формула урона: 6 + floor(explosives / 2); соседям — половина вниз.
	var formula_cases: Array = [
		[0, 6, 3], [1, 6, 3], [2, 7, 3], [3, 7, 3], [4, 8, 4], [5, 8, 4], [6, 9, 4],
	]
	for row in formula_cases:
		var explosives: int = int(row[0])
		var expected_full: int = int(row[1])
		var expected_half: int = int(row[2])
		var expert: Dictionary = _grenade_unit(
			"player", "player", Vector2i(2, 2), 14, 1, {"throwing": 0, "explosives": explosives}
		)
		var core_target: Dictionary = _fighter("enemy_1", "enemy", Vector2i(4, 2), 30, "")
		var neighbor: Dictionary = _fighter("enemy_2", "enemy", Vector2i(5, 2), 30, "")
		var formula_state: Dictionary = CombatCore.create_state([expert, core_target, neighbor], [], _catalog())
		var formula_result: Dictionary = CombatCore.resolve_grenade(
			formula_state, "player", Vector2i(4, 2), _checker_for_dice([20]), rng
		)
		eq(_last_log(formula_result).get("damage", 0), expected_full, "explosives %d: урон эпицентра %d" % [explosives, expected_full])
		eq(CombatCore.get_unit(formula_result, "enemy_1").get("hp", -1), 30 - expected_full, "explosives %d: HP эпицентра" % explosives)
		eq(CombatCore.get_unit(formula_result, "enemy_2").get("hp", -1), 30 - expected_half, "explosives %d: HP соседа" % explosives)


func test_grenade_failure_scatters_one_cell_using_rng_direction_order() -> void:
	var offsets: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	var outer_ids: Array[String] = ["enemy_2", "enemy_3", "enemy_4", "enemy_5"]
	var target_cell := Vector2i(5, 2)
	for index in range(4):
		var thrower: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 14, 1)
		var enemy_target: Dictionary = _fighter("enemy_1", "enemy", target_cell, 20, "")
		# Внешние юниты стоят на шаг дальше возможных клеток разброса (не блокируют их).
		var outer_cells: Array[Vector2i] = [
			Vector2i(5, 0), Vector2i(7, 2), Vector2i(5, 4), Vector2i(3, 2),
		]
		var units: Array = [thrower, enemy_target]
		for outer_index in range(4):
			units.append(_fighter(outer_ids[outer_index], "enemy", outer_cells[outer_index], 20, ""))
		var state: Dictionary = CombatCore.create_state(units, [], _catalog())
		var seed_value: int = _seed_for_scatter(index)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		var probe: RandomNumberGenerator = RandomNumberGenerator.new()
		probe.seed = seed_value
		eq(probe.randi_range(0, 3), index, "seed соответствует индексу направления %d" % index)
		var result: Dictionary = CombatCore.resolve_grenade(
			state, "player", target_cell, _checker_for_dice([5]), rng
		)
		eq(rng.state, probe.state, "провал расходует ровно одно значение RNG")
		var expected_center: Vector2i = target_cell + offsets[index]
		var entry: Dictionary = _last_log(result)
		eq(entry.get("type", ""), "grenade", "запись grenade")
		eq(entry.get("outcome", -1), SkillCore.Outcome.FAILURE, "d20 5 — провал броска")
		eq(entry.get("die", 0), 5, "в журнале бросок 5")
		eq(entry.get("total", 0), 5, "итог 5 без навыков")
		eq(entry.get("target_cell", Vector2i(-1, -1)), target_cell, "целевая клетка сохранена в журнале")
		eq(entry.get("center", Vector2i(-1, -1)), expected_center, "направление %d: эпицентр на соседней клетке" % index)
		eq(entry.get("scattered", false), true, "направление %d: scattered=true" % index)
		eq(entry.get("damage", 0), 6, "полный урон 6 при explosives 0")
		# Клетка разброса свободна, поэтому полный урон никому не достаётся:
		# цель в исходной клетке и внешний юнит со стороны разброса — соседи эпицентра (3 урона).
		eq(
			(entry.get("hits", []) as Array).size(),
			2,
			"направление %d: задеты цель и внешний юнит со стороны разброса" % index
		)
		eq(CombatCore.get_unit(result, "enemy_1").get("hp", -1), 17, "направление %d: цель получает половину 3" % index)
		eq(
			CombatCore.get_unit(result, outer_ids[index]).get("hp", -1),
			17,
			"направление %d: юнит со стороны разброса получает половину 3" % index
		)
		for other_index in range(4):
			if other_index == index:
				continue
			eq(
				CombatCore.get_unit(result, outer_ids[other_index]).get("hp", -1),
				20,
				"направление %d: юнит %s вне радиуса" % [index, outer_ids[other_index]]
			)
		eq(CombatCore.get_unit(result, "player").get("ap", -1), 0, "провал тоже тратит 2 AP")
		eq(CombatCore.get_unit(result, "player").get("grenades", -1), 0, "провал расходует гранату")
		eq((result.get("log", []) as Array).size(), 1, "одна запись grenade")

	# Заблокированное направление: препятствие — граната остаётся в целевой клетке.
	var blocked_thrower: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 14, 1)
	var blocked_state: Dictionary = CombatCore.create_state(
		[blocked_thrower, _fighter("enemy_1", "enemy", Vector2i(5, 2), 20, ""),
		_fighter("enemy_2", "enemy", Vector2i(10, 10), 20, "")],
		[{"cell": Vector2i(5, 1), "cover": "full"}],
		_catalog()
	)
	var blocked_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	blocked_rng.seed = _seed_for_scatter(0)
	var blocked: Dictionary = CombatCore.resolve_grenade(
		blocked_state, "player", Vector2i(5, 2), _checker_for_dice([5]), blocked_rng
	)
	var blocked_entry: Dictionary = _last_log(blocked)
	eq(blocked_entry.get("center", Vector2i(-1, -1)), Vector2i(5, 2), "препятствие: граната остаётся в цели")
	eq(blocked_entry.get("scattered", true), false, "препятствие: scattered=false")
	eq(CombatCore.get_unit(blocked, "enemy_1").get("hp", -1), 14, "препятствие: цель в эпицентре получает 6")
	eq(CombatCore.get_unit(blocked, "enemy_2").get("hp", -1), 20, "препятствие: дальний враг не задет")

	# Заблокированное направление: живой юнит — граната остаётся в целевой клетке.
	var unit_block_state: Dictionary = CombatCore.create_state(
		[
			blocked_thrower,
			_fighter("enemy_1", "enemy", Vector2i(5, 2), 20, ""),
			_fighter("enemy_2", "enemy", Vector2i(6, 2), 20, ""),
		],
		[],
		_catalog()
	)
	var unit_block_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	unit_block_rng.seed = _seed_for_scatter(1)
	var unit_blocked: Dictionary = CombatCore.resolve_grenade(
		unit_block_state, "player", Vector2i(5, 2), _checker_for_dice([5]), unit_block_rng
	)
	eq(_last_log(unit_blocked).get("center", Vector2i(-1, -1)), Vector2i(5, 2), "живой юнит блокирует разброс")
	eq(_last_log(unit_blocked).get("scattered", true), false, "живой юнит: scattered=false")
	eq(CombatCore.get_unit(unit_blocked, "enemy_1").get("hp", -1), 14, "эпицентр остался в цели")
	eq(CombatCore.get_unit(unit_blocked, "enemy_2").get("hp", -1), 17, "юнит-блокер — сосед, получает 3")

	# Край сетки: разброс за границу — граната остаётся на месте.
	var edge_thrower: Dictionary = _grenade_unit("player", "player", Vector2i(8, 2), 14, 1)
	var edge_state: Dictionary = CombatCore.create_state(
		[edge_thrower, _fighter("enemy_1", "enemy", Vector2i(11, 2), 20, "")], [], _catalog()
	)
	var edge_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	edge_rng.seed = _seed_for_scatter(1)
	var edge_result: Dictionary = CombatCore.resolve_grenade(
		edge_state, "player", Vector2i(11, 2), _checker_for_dice([5]), edge_rng
	)
	eq(_last_log(edge_result).get("center", Vector2i(-1, -1)), Vector2i(11, 2), "край сетки: граната остаётся в цели")
	eq(_last_log(edge_result).get("scattered", true), false, "край сетки: scattered=false")
	eq(CombatCore.get_unit(edge_result, "enemy_1").get("hp", -1), 14, "край сетки: цель получает полный урон")

	# Мёртвый юнит не блокирует разброс.
	var corpse: Dictionary = _fighter("enemy_2", "enemy", Vector2i(5, 1), 8, "")
	corpse["hp"] = 0
	var corpse_state: Dictionary = CombatCore.create_state(
		[blocked_thrower, _fighter("enemy_1", "enemy", Vector2i(5, 2), 20, ""), corpse],
		[],
		_catalog()
	)
	var corpse_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	corpse_rng.seed = _seed_for_scatter(0)
	var corpse_result: Dictionary = CombatCore.resolve_grenade(
		corpse_state, "player", Vector2i(5, 2), _checker_for_dice([5]), corpse_rng
	)
	eq(_last_log(corpse_result).get("center", Vector2i(-1, -1)), Vector2i(5, 1), "мёртвый юнит не блокирует разброс")
	eq(_last_log(corpse_result).get("scattered", false), true, "разброс на клетку с трупом")
	for hit_value in _last_log(corpse_result).get("hits", []):
		expect(
			String((hit_value as Dictionary).get("unit_id", "")) != "enemy_2",
			"мёртвый юнит не получает урон"
		)


func test_grenade_crit_failure_explodes_in_hand_and_refresh_status() -> void:
	var thrower: Dictionary = _grenade_unit(
		"player", "player", Vector2i(2, 2), 14, 2, {"throwing": 2, "explosives": 2}
	)
	var ally: Dictionary = _fighter("player_ally", "player", Vector2i(3, 2), 10, "")
	var enemy_adj: Dictionary = _fighter("enemy_1", "enemy", Vector2i(1, 2), 20, "")
	var enemy_target: Dictionary = _fighter("enemy_2", "enemy", Vector2i(5, 2), 20, "")
	var enemy_far: Dictionary = _fighter("enemy_3", "enemy", Vector2i(10, 10), 20, "")
	var state: Dictionary = CombatCore.create_state(
		[thrower, ally, enemy_adj, enemy_target, enemy_far], [], _catalog()
	)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 777
	var before: int = rng.state
	var result: Dictionary = CombatCore.resolve_grenade(
		state, "player", Vector2i(5, 2), _checker_for_dice([1]), rng
	)
	eq(rng.state, before, "крит. провал не трогает RNG разброса")
	var entry: Dictionary = _last_log(result)
	eq(entry.get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "натуральная 1 — крит. провал")
	eq(entry.get("center", Vector2i(-1, -1)), Vector2i(2, 2), "взрыв в руке: эпицентр в клетке бросившего")
	eq(entry.get("target_cell", Vector2i(-1, -1)), Vector2i(5, 2), "целевая клетка сохранена в журнале")
	eq(entry.get("scattered", true), false, "взрыв в руке не считается разбросом")
	eq(entry.get("damage", 0), 7, "урон в руке: 6 + floor(explosives 2 / 2) = 7")
	eq(CombatCore.get_unit(result, "player").get("hp", -1), 7, "бросавший получает полный урон")
	eq(CombatCore.get_unit(result, "player_ally").get("hp", -1), 7, "союзник рядом получает половину 3")
	eq(CombatCore.get_unit(result, "enemy_1").get("hp", -1), 17, "враг рядом получает половину 3")
	eq(CombatCore.get_unit(result, "enemy_2").get("hp", -1), 20, "цель вдалеке не задета")
	eq(CombatCore.get_unit(result, "enemy_3").get("hp", -1), 20, "дальний враг не задет")
	eq(CombatCore.get_unit(result, "player").get("ap", -1), 0, "крит. провал тратит 2 AP")
	eq(CombatCore.get_unit(result, "player").get("grenades", -1), 1, "граната расходуется при крит. провале")
	var hits: Array = entry.get("hits", [])
	eq(hits.size(), 3, "в руке задеты трое")
	eq((hits[0] as Dictionary).get("unit_id", ""), "player", "в hits бросавший первым")
	eq((hits[0] as Dictionary).get("damage", 0), 7, "бросавший получает 7")
	eq((hits[1] as Dictionary).get("unit_id", ""), "player_ally", "затем союзник")
	eq((hits[2] as Dictionary).get("unit_id", ""), "enemy_1", "затем враг по id")

	# Смерть бросавшего от своей гранаты — поражение (refresh_status).
	var frail: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 7, 1, {"explosives": 2})
	var far_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(10, 10), 8, "")
	var frail_state: Dictionary = _combat_state(frail, far_enemy)
	var defeat: Dictionary = CombatCore.resolve_grenade(
		frail_state, "player", Vector2i(4, 2), _checker_for_dice([1]), rng
	)
	eq(CombatCore.get_unit(defeat, "player").get("hp", -1), 0, "HP не уходит в минус")
	eq(defeat.get("status", ""), CombatCore.STATUS_DEFEAT, "смерть игрока — поражение")
	eq(CombatCore.active_unit_id(defeat), "", "в поражении активного юнита нет")

	# Смерть последнего врага от собственной гранаты — победа; правило симметрично.
	var enemy_thrower: Dictionary = _grenade_unit(
		"enemy_1", "enemy", Vector2i(4, 2), 7, 1, {"explosives": 2}
	)
	var player_far: Dictionary = _fighter("player", "player", Vector2i(10, 10), 14, "")
	var enemy_state: Dictionary = _combat_state(player_far, enemy_thrower)
	var enemy_turn: Dictionary = CombatCore.end_turn(enemy_state)
	eq(CombatCore.active_unit_id(enemy_turn), "enemy_1", "ход перешёл врагу")
	var victory: Dictionary = CombatCore.resolve_grenade(
		enemy_turn, "enemy_1", Vector2i(6, 2), _checker_for_dice([1]), rng
	)
	eq(CombatCore.get_unit(victory, "enemy_1").get("hp", -1), 0, "враг погиб от своей гранаты")
	eq(victory.get("status", ""), CombatCore.STATUS_VICTORY, "гибель всех врагов — победа")
	eq(CombatCore.get_unit(victory, "enemy_1").get("grenades", -1), 0, "враг израсходовал гранату")

	# Успешная граната врага по игроку — поражение; расход гранаты и AP врага.
	var enemy_thrower_ok: Dictionary = _grenade_unit("enemy_1", "enemy", Vector2i(4, 2), 8, 1)
	var fragile_player: Dictionary = _fighter("player", "player", Vector2i(6, 2), 4, "")
	var e_state: Dictionary = _combat_state(fragile_player, enemy_thrower_ok)
	var e_turn: Dictionary = CombatCore.end_turn(e_state)
	var e_result: Dictionary = CombatCore.resolve_grenade(
		e_turn, "enemy_1", Vector2i(6, 2), _checker_for_dice([20]), rng
	)
	eq(_last_log(e_result).get("outcome", -1), SkillCore.Outcome.CRITICAL_SUCCESS, "враг бросил гранату успешно")
	eq(CombatCore.get_unit(e_result, "player").get("hp", -1), 0, "граната врага убивает игрока (6 урона)")
	eq(e_result.get("status", ""), CombatCore.STATUS_DEFEAT, "поражение игрока после гранаты врага")
	eq(CombatCore.get_unit(e_result, "enemy_1").get("ap", -1), 0, "враг потратил 2 AP")
	eq(CombatCore.get_unit(e_result, "enemy_1").get("grenades", -1), 0, "враг потратил гранату")

	# lucky/unlucky действуют на бросок гранаты через check_fn по общим правилам §7.
	var lucky_thrower: Dictionary = _grenade_unit(
		"player", "player", Vector2i(2, 2), 14, 1, {"throwing": 10, "explosives": 0}, ["lucky"]
	)
	var lucky_far_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(10, 10), 8, "")
	var lucky_state: Dictionary = _combat_state(lucky_thrower, lucky_far_enemy)
	var lucky_result: Dictionary = CombatCore.resolve_grenade(
		lucky_state, "player", Vector2i(4, 2), _checker_for_dice([1]), rng
	)
	eq(_last_log(lucky_result).get("outcome", -1), SkillCore.Outcome.SUCCESS, "lucky: натуральная 1 не крит. провал, 1 + 10 + 1 = 12 — успех")
	eq(_last_log(lucky_result).get("center", Vector2i(-1, -1)), Vector2i(4, 2), "lucky: граната падает в цель")
	var unlucky_thrower: Dictionary = _grenade_unit(
		"player", "player", Vector2i(2, 2), 14, 1, {"throwing": 0, "explosives": 0}, ["unlucky"]
	)
	var unlucky_state: Dictionary = _combat_state(unlucky_thrower, lucky_far_enemy)
	var unlucky_result: Dictionary = CombatCore.resolve_grenade(
		unlucky_state, "player", Vector2i(4, 2), _checker_for_dice([2]), rng
	)
	eq(_last_log(unlucky_result).get("outcome", -1), SkillCore.Outcome.CRITICAL_FAILURE, "unlucky: натуральная 2 — крит. провал")
	eq(_last_log(unlucky_result).get("center", Vector2i(-1, -1)), Vector2i(2, 2), "unlucky: взрыв в руке")
	eq(CombatCore.get_unit(unlucky_result, "player").get("hp", -1), 8, "unlucky: бросавший получает 6 урона")


func test_grenade_uses_game_check_and_game_rng_without_consuming_on_invalid() -> void:
	var thrower: Dictionary = _grenade_unit("player", "player", Vector2i(2, 2), 14, 1)
	var enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 2), 20, "")
	var state: Dictionary = CombatCore.create_state([thrower, enemy], [], _catalog())

	var seed_value: int = _seed_for_grenade_failure(5, 2)
	expect(seed_value > 0, "найден seed для d20 5 и разброса на юг")
	var game: Variant = GameScript.new()
	game.start_run(seed_value)
	var game_rng: RandomNumberGenerator = game.get("rng")

	# Отклонённые броски не вызывают проверку и не расходуют Game.rng.
	var rng_before: int = game_rng.state
	var self_target: Dictionary = CombatCore.resolve_grenade(
		state, "player", Vector2i(2, 2), Callable(game, "check"), game_rng
	)
	eq(self_target, state, "бросок в свою клетку отклонён")
	eq(game_rng.state, rng_before, "отклонённый бросок не тронул Game.rng")
	var out_of_range: Dictionary = CombatCore.resolve_grenade(
		state, "player", Vector2i(2, 7), Callable(game, "check"), game_rng
	)
	eq(out_of_range, state, "цель вне дальности отклонена")
	eq(game_rng.state, rng_before, "цель вне дальности не тронула Game.rng")

	# Валидный провал через Game.check: d20 5 из Game.rng, затем разброс на юг (индекс 2).
	var result: Dictionary = CombatCore.resolve_grenade(
		state, "player", Vector2i(5, 2), Callable(game, "check"), game_rng
	)
	var entry: Dictionary = _last_log(result)
	eq(entry.get("type", ""), "grenade", "через Game.check пишется grenade")
	eq(entry.get("die", 0), 5, "первый бросок Game.rng — d20 5")
	eq(entry.get("outcome", -1), SkillCore.Outcome.FAILURE, "провал проверки Game.check")
	eq(entry.get("center", Vector2i(-1, -1)), Vector2i(5, 3), "разброс на юг из Game.rng")
	eq(entry.get("scattered", false), true, "граната разбросана")
	eq(CombatCore.get_unit(result, "enemy_1").get("hp", -1), 17, "цель в соседней клетке получает половину 3")
	eq(CombatCore.get_unit(result, "player").get("ap", -1), 0, "2 AP списаны")
	eq(CombatCore.get_unit(result, "player").get("grenades", -1), 0, "граната израсходована")
	eq((result.get("log", []) as Array).size(), 1, "одна запись grenade")
	game.free()

	# Без check_fn или rng — no-op, проверка не вызывается.
	var check: Dictionary = _counting_checker()
	eq(CombatCore.resolve_grenade(state, "player", Vector2i(5, 2)), state, "без check_fn и rng — no-op")
	eq(CombatCore.resolve_grenade(state, "player", Vector2i(5, 2), check["fn"]), state, "без rng — no-op")
	eq((check["box"] as Dictionary)["calls"], 0, "без rng проверка не вызывается")
	var fixed_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	fixed_rng.seed = 1
	eq(CombatCore.resolve_grenade(state, "player", Vector2i(5, 2), Callable(), fixed_rng), state, "без check_fn — no-op")

	# Битый результат проверки — no-op без расхода гранаты, AP и RNG.
	var malformed: Callable = func(
		_actor: Dictionary,
		_primary: StringName,
		_difficulty: int,
		_secondary: StringName,
		_extra_modifier: int
	) -> Dictionary:
		return {}
	var malformed_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	malformed_rng.seed = 42
	var malformed_before: int = malformed_rng.state
	var rejected: Dictionary = CombatCore.resolve_grenade(
		state, "player", Vector2i(5, 2), malformed, malformed_rng
	)
	eq(rejected, state, "битая проверка — равная копия состояния")
	eq(malformed_rng.state, malformed_before, "битая проверка не тронула RNG")
	var bad_outcome: Callable = func(
		_actor: Dictionary,
		_primary: StringName,
		_difficulty: int,
		_secondary: StringName,
		_extra_modifier: int
	) -> Dictionary:
		return {"outcome": 99, "die": 10, "total": 10}
	var bad_outcome_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	bad_outcome_rng.seed = 43
	var bad_outcome_before: int = bad_outcome_rng.state
	eq(
		CombatCore.resolve_grenade(state, "player", Vector2i(5, 2), bad_outcome, bad_outcome_rng),
		state,
		"некорректный outcome — равная копия состояния"
	)
	eq(bad_outcome_rng.state, bad_outcome_before, "некорректный outcome не тронул RNG")

	# Мало AP, нет гранат и цель-препятствие — no-op без вызова проверки и RNG.
	var moved_state: Dictionary = CombatCore.move_unit(state, "player", Vector2i(2, 3))
	var moved_check: Dictionary = _counting_checker()
	var moved_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	moved_rng.seed = 44
	var moved_before: int = moved_rng.state
	eq(
		CombatCore.resolve_grenade(moved_state, "player", Vector2i(5, 2), moved_check["fn"], moved_rng),
		moved_state,
		"при 1 AP бросок — no-op"
	)
	eq((moved_check["box"] as Dictionary)["calls"], 0, "при 1 AP проверка не вызывается")
	eq(moved_rng.state, moved_before, "при 1 AP RNG не расходуется")
	var no_grenades_state: Dictionary = CombatCore.create_state(
		[_grenade_unit("player", "player", Vector2i(2, 2), 14, 0), enemy], [], _catalog()
	)
	var no_grenades_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_grenade(
			no_grenades_state, "player", Vector2i(5, 2), no_grenades_check["fn"], moved_rng
		),
		no_grenades_state,
		"без гранат бросок — no-op"
	)
	eq((no_grenades_check["box"] as Dictionary)["calls"], 0, "без гранат проверка не вызывается")
	eq(moved_rng.state, moved_before, "без гранат RNG не расходуется")
	var obstacle_state: Dictionary = CombatCore.create_state(
		[thrower, enemy], [{"cell": Vector2i(4, 2), "cover": "full"}], _catalog()
	)
	var obstacle_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_grenade(
			obstacle_state, "player", Vector2i(4, 2), obstacle_check["fn"], moved_rng
		),
		obstacle_state,
		"цель-препятствие — no-op"
	)
	eq((obstacle_check["box"] as Dictionary)["calls"], 0, "цель-препятствие: проверка не вызывается")
	eq(moved_rng.state, moved_before, "цель-препятствие не тронула RNG")

	# Не в свой ход и в терминальном статусе проверка не вызывается.
	var enemy_turn: Dictionary = CombatCore.end_turn(state)
	var turn_check: Dictionary = _counting_checker()
	var enemy_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	enemy_rng.seed = 9
	eq(
		CombatCore.resolve_grenade(enemy_turn, "player", Vector2i(5, 2), turn_check["fn"], enemy_rng),
		enemy_turn,
		"не в свой ход — no-op"
	)
	eq((turn_check["box"] as Dictionary)["calls"], 0, "не в свой ход проверка не вызывается")
	var dead_enemy: Dictionary = _fighter("enemy_1", "enemy", Vector2i(5, 2), 20, "")
	dead_enemy["hp"] = 0
	var victory_state: Dictionary = CombatCore.create_state([thrower, dead_enemy], [], _catalog())
	var victory_check: Dictionary = _counting_checker()
	eq(
		CombatCore.resolve_grenade(victory_state, "player", Vector2i(4, 2), victory_check["fn"], enemy_rng),
		victory_state,
		"в победе бросок — no-op"
	)
	eq((victory_check["box"] as Dictionary)["calls"], 0, "в терминальном статусе проверка не вызывается")


func _grenade_unit(
	unit_id: String,
	team: String,
	cell: Vector2i,
	hp: int,
	grenades: int,
	skills: Dictionary = {},
	perks: Array = [],
	attributes: Dictionary = {}
) -> Dictionary:
	var unit: Dictionary = _fighter(unit_id, team, cell, hp, "", skills, perks, attributes)
	unit["grenades"] = grenades
	return unit


## Seed, при котором первое значение randi_range(0, 3) равно direction_index.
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


## Число успешных толчков при переборе d20 1..20 (игрок в (2,2), враг в (3,2)).
func _count_push_successes(player: Dictionary, enemy: Dictionary) -> int:
	var state: Dictionary = _combat_state(player, enemy)
	var successes: int = 0
	for die in range(1, 21):
		var result: Dictionary = CombatCore.resolve_push(
			state, "player", "enemy_1", _checker_for_dice([die])
		)
		if bool(_last_log(result).get("success", false)):
			successes += 1
	return successes


## Число успешных уклонений при переборе d20 1..20 (игрок (2,2) уходит от (3,2) в (2,4)).
func _count_dodge_successes(player: Dictionary, enemy: Dictionary) -> int:
	var state: Dictionary = _combat_state(player, enemy)
	var dodged: int = 0
	for die in range(1, 21):
		var result: Dictionary = CombatCore.move_unit(
			state, "player", Vector2i(2, 4), _checker_for_dice([die])
		)
		if bool(_last_log(result).get("dodged", false)):
			dodged += 1
	return dodged
