extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")


func _unit(unit_id: String, team: String, cell: Vector2i, hp: int = 10) -> Dictionary:
	return {
		"id": unit_id,
		"team": team,
		"cell": cell,
		"hp": hp,
		"max_hp": hp,
	}


func _ongoing_state() -> Dictionary:
	return CombatCore.create_state([
		_unit("enemy_2", "enemy", Vector2i(9, 9), 8),
		_unit("player", "player", Vector2i(5, 5), 14),
		_unit("enemy_1", "enemy", Vector2i(11, 1), 6),
	])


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
