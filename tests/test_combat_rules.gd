extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")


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
