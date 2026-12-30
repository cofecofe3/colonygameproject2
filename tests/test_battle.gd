extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const BATTLE_SCENE := preload("res://scenes/combat/battle.tscn")


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func _game() -> Node:
	return _root().get_node("Game")


func _loc() -> Node:
	return _root().get_node("Loc")


func _spawn_battle() -> Node2D:
	var battle: Node2D = BATTLE_SCENE.instantiate()
	_root().add_child(battle)
	return battle


func _free_battle(battle: Node2D) -> void:
	if is_instance_valid(battle):
		battle.free()


func _reset_game() -> void:
	var game: Node = _game()
	game.call("start_run", int(game.get("DEFAULT_SEED")))
	game.call("set_actor", {})


func _marker_by_id(board: Node2D, unit_id: String) -> Node2D:
	var markers: Array = board.call("get_unit_markers")
	for marker_value in markers:
		var marker: Node2D = marker_value as Node2D
		if String(marker.get_meta("id", "")) == unit_id:
			return marker
	return null


func test_battle_scene_builds_state_from_data_and_actor_and_syncs_board() -> void:
	var game: Node = _game()
	game.call("start_run", int(game.get("DEFAULT_SEED")))
	game.call("set_actor", {"preset": "preset_soldier", "perks": ["tough"]})

	var battle: Node2D = _spawn_battle()
	var state: Dictionary = battle.call("get_state")
	eq(state.get("status", ""), CombatCore.STATUS_ONGOING, "бой начинается в статусе ongoing")
	eq(state.get("active_unit_id", ""), "player", "первым ходит игрок")
	eq(state.get("round", 0), 1, "первый раунд")
	eq(CombatCore.turn_order(state), ["player", "enemy_1", "enemy_2"] as Array[String], "очередь игрок → враги по id")

	var player: Dictionary = CombatCore.get_unit(state, "player")
	eq(player.get("cell", GridCore.INVALID_CELL), Vector2i(4, 5), "стартовая клетка игрока из данных боя")
	eq(player.get("max_hp", 0), 17, "HP игрока 14 + 3 за tough через CharacterRules")
	eq(player.get("hp", 0), 17, "HP игрока на старте полное")
	eq(player.get("ap", 0), 2, "AP игрока на старте = 2")
	eq(CombatCore.get_unit(state, "enemy_1").get("max_hp", 0), 6, "HP enemy_1 из данных")
	eq(CombatCore.get_unit(state, "enemy_1").get("cell", GridCore.INVALID_CELL), Vector2i(7, 5), "клетка enemy_1")
	eq(CombatCore.get_unit(state, "enemy_2").get("max_hp", 0), 8, "HP enemy_2 из данных")
	eq(CombatCore.get_unit(state, "enemy_2").get("cell", GridCore.INVALID_CELL), Vector2i(3, 8), "клетка enemy_2")

	var obstacle: Dictionary = CombatCore.obstacle_at(state, Vector2i(5, 3))
	eq(obstacle.get("cover", ""), CombatCore.COVER_FULL, "препятствие доски попало в состояние")
	eq((state.get("obstacles", []) as Array).size(), 5, "все 5 объектов доски — препятствия")
	eq(CombatCore.can_move_to(state, "player", Vector2i(5, 3)), false, "в объект доски ходить нельзя")

	var board: Node2D = battle.call("get_board")
	expect(board != null, "в боевой сцене есть доска")
	var markers: Array = board.call("get_unit_markers")
	eq(markers.size(), 3, "плейсхолдеры заменены тремя юнитами боя")
	for unit_id in ["player", "enemy_1", "enemy_2"]:
		var marker: Node2D = _marker_by_id(board, unit_id)
		expect(marker != null, "маркер %s есть на доске" % unit_id)
		if marker == null:
			continue
		var unit: Dictionary = CombatCore.get_unit(state, unit_id)
		var cell: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
		eq(marker.get_meta("cell", GridCore.INVALID_CELL), cell, "маркер %s в клетке юнита" % unit_id)
		eq(marker.position, board.call("cell_center", cell), "маркер %s в центре клетки" % unit_id)
		eq(marker.get_parent(), board.get_node("Entities"), "маркер %s под Entities (Y-sort)" % unit_id)
	var player_marker: Node2D = _marker_by_id(board, "player")
	expect(player_marker != null and bool(player_marker.get_meta("active", false)), "маркер игрока помечен активным")
	var enemy_marker: Node2D = _marker_by_id(board, "enemy_1")
	expect(enemy_marker != null and not bool(enemy_marker.get_meta("active", true)), "маркер врага не активен")

	var status_label: Label = battle.get_node("UILayer/HUD/Column/Status") as Label
	expect(status_label != null, "статус боя есть в HUD")
	var expected_status: String = String(_loc().call(
		"t",
		&"ui.battle.status.turn",
		[String(_loc().call("t", &"ui.battle.unit.player")), 2, 1]
	))
	eq(status_label.text, expected_status, "HUD показывает ход, AP и раунд из состояния")
	var end_turn_button: Button = battle.get_node("UILayer/HUD/Column/Buttons/EndTurn") as Button
	expect(end_turn_button != null and not end_turn_button.disabled, "кнопка конца хода доступна в ongoing")

	_free_battle(battle)
	_reset_game()


func test_battle_click_and_end_turn_delegate_to_combat_core_and_update_board() -> void:
	_reset_game()
	var battle: Node2D = _spawn_battle()
	var board: Node2D = battle.call("get_board")
	var status_label: Label = battle.get_node("UILayer/HUD/Column/Status") as Label
	var end_turn_button: Button = battle.get_node("UILayer/HUD/Column/Buttons/EndTurn") as Button
	var restart_button: Button = battle.get_node("UILayer/HUD/Column/Buttons/Restart") as Button

	var initial: Dictionary = battle.call("get_state")
	var unreachable: Dictionary = battle.call("click_cell", Vector2i(10, 5))
	eq(CombatCore.get_unit(unreachable, "player").get("cell", GridCore.INVALID_CELL), Vector2i(4, 5), "клик дальше 4 клеток не двигает")
	eq(CombatCore.get_unit(unreachable, "player").get("ap", 0), 2, "неудачный клик не тратит AP")
	var blocked: Dictionary = battle.call("click_cell", Vector2i(5, 3))
	eq(CombatCore.get_unit(blocked, "player").get("cell", GridCore.INVALID_CELL), Vector2i(4, 5), "клик по препятствию не двигает")
	var occupied: Dictionary = battle.call("click_cell", Vector2i(7, 5))
	eq(CombatCore.get_unit(occupied, "player").get("cell", GridCore.INVALID_CELL), Vector2i(4, 5), "клик по врагу не двигает")
	eq(initial.get("active_unit_id", ""), CombatCore.active_unit_id(unreachable), "активный юнит не сменился")

	# Клик через доску (экранная точка → клетка → сигнал cell_clicked → battle.click_cell).
	var screen_pos: Vector2 = board.call("screen_position_of_cell", Vector2i(6, 5))
	eq(board.call("click_at_screen_position", screen_pos), Vector2i(6, 5), "доска вернула клетку клика")
	var moved: Dictionary = battle.call("get_state")
	eq(CombatCore.get_unit(moved, "player").get("cell", GridCore.INVALID_CELL), Vector2i(6, 5), "клик по доске переместил игрока")
	eq(CombatCore.get_unit(moved, "player").get("ap", 0), 1, "перемещение списало 1 AP")
	eq((moved.get("log", []) as Array).size(), 1, "ход записан в журнал ядром")
	var player_marker: Node2D = _marker_by_id(board, "player")
	expect(player_marker != null, "маркер игрока существует")
	if player_marker != null:
		eq(player_marker.position, board.call("cell_center", Vector2i(6, 5)), "маркер игрока сдвинулся на доске")

	var second: Dictionary = battle.call("click_cell", Vector2i(6, 3))
	eq(CombatCore.get_unit(second, "player").get("cell", GridCore.INVALID_CELL), Vector2i(6, 3), "второе перемещение за 1 AP")
	eq(CombatCore.get_unit(second, "player").get("ap", 0), 0, "после двух перемещений AP = 0")
	var no_ap: Dictionary = battle.call("click_cell", Vector2i(6, 2))
	eq(CombatCore.get_unit(no_ap, "player").get("cell", GridCore.INVALID_CELL), Vector2i(6, 3), "без AP сцена не двигает юнита")
	eq(CombatCore.get_unit(no_ap, "player").get("ap", 0), 0, "AP остаётся 0")

	end_turn_button.emit_signal("pressed")
	var enemy_turn: Dictionary = battle.call("get_state")
	eq(enemy_turn.get("active_unit_id", ""), "enemy_1", "кнопка конца хода передаёт ход enemy_1")
	eq(CombatCore.get_unit(enemy_turn, "enemy_1").get("ap", 0), 2, "enemy_1 начал ход с 2 AP")
	eq(CombatCore.get_unit(enemy_turn, "player").get("ap", 0), 0, "AP игрока сброшены в конце хода")
	var enemy_marker: Node2D = _marker_by_id(board, "enemy_1")
	expect(enemy_marker != null and bool(enemy_marker.get_meta("active", false)), "активный маркер переключился на enemy_1")
	player_marker = _marker_by_id(board, "player")
	expect(player_marker != null and not bool(player_marker.get_meta("active", true)), "маркер игрока больше не активен")
	var expected_enemy_status: String = String(_loc().call(
		"t",
		&"ui.battle.status.turn",
		[String(_loc().call("t", &"ui.battle.unit.enemy")), 2, 1]
	))
	eq(status_label.text, expected_enemy_status, "HUD показывает ход врага")

	battle.call("end_turn")
	var enemy_2_turn: Dictionary = battle.call("get_state")
	eq(enemy_2_turn.get("active_unit_id", ""), "enemy_2", "после enemy_1 — enemy_2")
	battle.call("end_turn")
	var round_two: Dictionary = battle.call("get_state")
	eq(round_two.get("active_unit_id", ""), "player", "после последнего врага снова игрок")
	eq(round_two.get("round", 0), 2, "раунд увеличился через ядро")
	eq(CombatCore.get_unit(round_two, "player").get("ap", 0), 2, "AP игрока восстановлены в новом раунде")

	restart_button.emit_signal("pressed")
	var restarted: Dictionary = battle.call("get_state")
	eq(restarted.get("active_unit_id", ""), "player", "перезапуск возвращает ход игроку")
	eq(restarted.get("round", 0), 1, "перезапуск сбрасывает раунд")
	eq(CombatCore.get_unit(restarted, "player").get("cell", GridCore.INVALID_CELL), Vector2i(4, 5), "перезапуск возвращает стартовую клетку")
	eq(CombatCore.get_unit(restarted, "player").get("ap", 0), 2, "перезапуск возвращает 2 AP")
	eq((restarted.get("log", []) as Array).size(), 0, "перезапуск очищает журнал")
	eq((board.call("get_unit_markers") as Array).size(), 3, "после перезапуска на доске три юнита")

	_free_battle(battle)
	_reset_game()


func test_battle_terminal_states_show_core_status_and_disable_end_turn() -> void:
	_reset_game()
	var battle: Node2D = _spawn_battle()
	var board: Node2D = battle.call("get_board")
	var status_label: Label = battle.get_node("UILayer/HUD/Column/Status") as Label
	var end_turn_button: Button = battle.get_node("UILayer/HUD/Column/Buttons/EndTurn") as Button

	var victory_state: Dictionary = battle.call("get_state")
	for unit_value in (victory_state.get("units", []) as Array):
		if String((unit_value as Dictionary).get("team", "")) == CombatCore.TEAM_ENEMY:
			(unit_value as Dictionary)["hp"] = 0
	victory_state = CombatCore.refresh_status(victory_state)
	battle.set("_state", victory_state)
	battle.call("_apply_state")
	eq(String(victory_state.get("status", "")), CombatCore.STATUS_VICTORY, "ядро зафиксировало победу")
	eq(status_label.text, String(_loc().call("t", &"ui.battle.status.victory")), "HUD показывает победу")
	eq(end_turn_button.disabled, true, "после победы конец хода заблокирован")
	eq((board.call("get_unit_markers") as Array).size(), 1, "погибшие враги скрыты с доски")

	battle.call("start_battle")
	var defeat_state: Dictionary = battle.call("get_state")
	for unit_value in (defeat_state.get("units", []) as Array):
		if String((unit_value as Dictionary).get("team", "")) == CombatCore.TEAM_PLAYER:
			(unit_value as Dictionary)["hp"] = 0
	defeat_state = CombatCore.refresh_status(defeat_state)
	battle.set("_state", defeat_state)
	battle.call("_apply_state")
	eq(String(defeat_state.get("status", "")), CombatCore.STATUS_DEFEAT, "ядро зафиксировало поражение")
	eq(status_label.text, String(_loc().call("t", &"ui.battle.status.defeat")), "HUD показывает поражение")
	eq(end_turn_button.disabled, true, "после поражения конец хода заблокирован")
	eq((board.call("get_unit_markers") as Array).size(), 2, "погибший игрок скрыт, враги остаются")

	_free_battle(battle)
	_reset_game()
