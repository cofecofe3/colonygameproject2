extends "res://tests/test_case.gd"

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CombatPreviewCore := preload("res://scripts/core/combat_preview.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const DialogueCore := preload("res://scripts/core/dialogue_rules.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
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


func _t(key: StringName, args: Array = []) -> String:
	return String(_loc().call("t", key, args))


func _button(battle: Node2D, path: String) -> Button:
	return battle.get_node_or_null(path) as Button


func _label(battle: Node2D, path: String) -> Label:
	return battle.get_node_or_null(path) as Label


func _test_actor(preset: String, skills: Dictionary, perks: Array = []) -> Dictionary:
	return {
		"preset": preset,
		"attributes": {
			"intellect": 2, "agility": 2, "strength": 2, "charisma": 2, "luck": 2,
		},
		"skills": skills,
		"perks": perks,
	}


func _mutate_unit(state: Dictionary, unit_id: String, changes: Dictionary) -> void:
	var units_value: Variant = state.get("units", [])
	if not (units_value is Array):
		return
	for unit_value in (units_value as Array):
		if not (unit_value is Dictionary):
			continue
		var unit: Dictionary = unit_value
		if String(unit.get("id", "")) != unit_id:
			continue
		for key in changes.keys():
			unit[key] = changes[key]
		return


func test_battle_t014_hud_weapons_grenades_and_action_panel() -> void:
	_reset_game()
	var game: Node = _game()
	game.call("set_actor", _test_actor(
		"preset_mechanic",
		{"mechanics": 3, "firearms": 2, "explosives": 1, "throwing": 1}
	))
	var battle: Node2D = _spawn_battle()
	var state: Dictionary = battle.call("get_state")

	var player: Dictionary = CombatCore.get_unit(state, "player")
	eq(player.get("weapon_id", ""), "wpn_carbine", "оружие игрока из снаряжения пресета")
	eq(player.get("grenades", 0), 1, "гранаты игрока из снаряжения пресета")
	eq(CombatCore.weapon_def(state, "wpn_carbine").get("damage", 0), 4, "каталог оружия загружен в бой")
	eq(CombatCore.weapon_def(state, "wpn_pistol").get("damage", 0), 3, "пистолет в каталоге боя")
	eq(CombatCore.get_unit(state, "enemy_1").get("weapon_id", ""), "wpn_pistol", "оружие enemy_1 из данных")
	eq(CombatCore.get_unit(state, "enemy_2").get("weapon_id", ""), "wpn_carbine", "оружие enemy_2 из данных")
	eq((state.get("obstacles", []) as Array).size(), 5, "препятствий по-прежнему 5")
	eq(CombatCore.obstacle_at(state, Vector2i(6, 6)).get("cover", ""), CombatCore.COVER_HALF, "half-укрытие из данных боя")
	eq(CombatCore.obstacle_at(state, Vector2i(5, 3)).get("cover", ""), CombatCore.COVER_FULL, "полное укрытие сохранено")

	var title_label: Label = _label(battle, "UILayer/HUD/Column/Title")
	expect(title_label != null and title_label.text == _t(&"ui.battle.title"), "заголовок HUD по ключу")
	var status_label: Label = _label(battle, "UILayer/HUD/Column/Status")
	eq(status_label.text, _t(&"ui.battle.status.turn", [_t(&"ui.battle.unit.player"), 2, 1]), "статус хода")
	var vitals_label: Label = _label(battle, "UILayer/HUD/Column/Vitals")
	eq(vitals_label.text, _t(&"ui.battle.hud.vitals", [14, 14, 2]), "HP/AP в HUD")
	var weapon_label: Label = _label(battle, "UILayer/HUD/Column/Weapon")
	eq(weapon_label.text, _t(&"ui.battle.hud.weapon", [_t(&"item.wpn_carbine.name"), _t(&"ui.battle.jam.ready")]), "оружие и статус клина в HUD")
	var turn_order_label: Label = _label(battle, "UILayer/HUD/Column/TurnOrder")
	var order_names: PackedStringArray = PackedStringArray([
		_t(&"ui.battle.unit.player"),
		_t(&"ui.battle.unit.enemy_id", ["enemy_1"]),
		_t(&"ui.battle.unit.enemy_id", ["enemy_2"]),
	])
	var separator: String = _t(&"ui.battle.hud.turn_separator")
	eq(turn_order_label.text, _t(&"ui.battle.hud.turn_order", [separator.join(order_names)]), "очередь хода в HUD")
	var forecast_label: Label = _label(battle, "UILayer/HUD/Column/Forecast")
	eq(forecast_label.text, _t(&"ui.battle.forecast.none"), "прогноз пуст по умолчанию")
	var log_label: Label = _label(battle, "UILayer/LogPanel/List/LogScroll/Log")
	eq(log_label.text, _t(&"ui.battle.log.empty"), "журнал пуст на старте")
	var log_title: Label = _label(battle, "UILayer/LogPanel/List/Title")
	eq(log_title.text, _t(&"ui.battle.log.title"), "заголовок журнала")
	var log_panel: Control = battle.get_node_or_null("UILayer/LogPanel") as Control
	expect(log_panel != null, "панель журнала есть")
	if log_panel != null:
		eq(log_panel.anchor_right, 1.0, "панель журнала прижата вправо (1280×720)")
		eq(log_panel.offset_left, -356.0, "ширина панели журнала")
		eq(log_panel.offset_right, -16.0, "отступ панели журнала от края")

	var actions: GridContainer = battle.get_node_or_null("UILayer/HUD/Column/Actions") as GridContainer
	expect(actions != null, "сетка действий есть")
	if actions != null:
		eq(actions.columns, 3, "кнопки действий в 3 колонки")
		eq(actions.get_child_count(), 6, "шесть кнопок действий")
	var action_keys: Dictionary = {
		"Move": &"ui.battle.action.move",
		"Attack": &"ui.battle.action.attack",
		"Aimed": &"ui.battle.action.aimed",
		"Push": &"ui.battle.action.push",
		"Grenade": &"ui.battle.action.grenade",
		"Repair": &"ui.battle.action.repair",
	}
	for node_name in action_keys.keys():
		var action_button: Button = _button(battle, "UILayer/HUD/Column/Actions/%s" % String(node_name))
		expect(action_button != null, "кнопка действия %s есть" % String(node_name))
		if action_button != null:
			eq(action_button.text, _t(action_keys[node_name]), "подпись действия %s" % String(node_name))
	eq(_button(battle, "UILayer/HUD/Column/Actions/Move").disabled, false, "перемещение доступно")
	eq(_button(battle, "UILayer/HUD/Column/Actions/Attack").disabled, false, "атака доступна")
	eq(_button(battle, "UILayer/HUD/Column/Actions/Aimed").disabled, false, "прицельный выстрел доступен")
	eq(_button(battle, "UILayer/HUD/Column/Actions/Push").disabled, true, "толчок вдали недоступен")
	eq(_button(battle, "UILayer/HUD/Column/Actions/Grenade").disabled, false, "граната доступна")
	eq(_button(battle, "UILayer/HUD/Column/Actions/Repair").disabled, true, "починка без клина недоступна")
	var end_turn_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/EndTurn")
	expect(end_turn_button != null and end_turn_button.text == _t(&"ui.battle.button.end_turn"), "седьмое действие — конец хода")
	if end_turn_button != null:
		eq(end_turn_button.disabled, false, "конец хода доступен")
	var confirm_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Confirm")
	expect(confirm_button != null, "кнопка подтверждения есть")
	if confirm_button != null:
		eq(confirm_button.text, _t(&"ui.battle.button.confirm"), "подпись подтверждения")
		eq(confirm_button.disabled, true, "подтверждение недоступно без выбора")
	var cancel_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Cancel")
	expect(cancel_button != null, "кнопка отмены есть")
	if cancel_button != null:
		eq(cancel_button.text, _t(&"ui.battle.button.cancel"), "подпись отмены")
		eq(cancel_button.disabled, true, "отмена недоступна в режиме перемещения")
	_free_battle(battle)
	_reset_game()


func test_battle_t014_attack_aimed_forecast_confirm_cancel_and_highlights() -> void:
	_reset_game()
	_game().call("set_actor", _test_actor(
		"preset_soldier",
		{"firearms": 4, "melee": 2, "throwing": 2, "explosives": 0, "mechanics": 1}
	))
	var battle: Node2D = _spawn_battle()
	var board: Node2D = battle.call("get_board")
	var state: Dictionary = battle.call("get_state")
	var forecast_label: Label = _label(battle, "UILayer/HUD/Column/Forecast")
	var log_label: Label = _label(battle, "UILayer/LogPanel/List/LogScroll/Log")
	var confirm_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Confirm")
	var cancel_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Cancel")
	var attack_button: Button = _button(battle, "UILayer/HUD/Column/Actions/Attack")
	var aimed_button: Button = _button(battle, "UILayer/HUD/Column/Actions/Aimed")

	battle.call("select_action", "repair")
	eq(battle.call("get_mode"), "move", "недоступная починка не включает режим")
	battle.call("select_action", "push")
	eq(battle.call("get_mode"), "move", "недоступный толчок не включает режим")

	aimed_button.emit_signal("pressed")
	eq(battle.call("get_mode"), "aimed", "кнопка включает прицельный выстрел")
	var aimed_forecast: Dictionary = battle.call("hover_cell", Vector2i(7, 5))
	var expected_aimed: Dictionary = CombatPreviewCore.forecast_shot(state, "player", "enemy_1", true)
	eq(aimed_forecast, expected_aimed, "прогноз прицельного совпадает с ядром")
	eq(String(aimed_forecast.get("action", "")), "aimed_shot", "тип прогноза прицельного")
	eq(int(aimed_forecast.get("extra_modifier", 0)), -2, "прицельный прогноз учитывает −2")
	eq(int(aimed_forecast.get("ap_cost", 0)), 2, "прицельный стоит 2 AP")
	eq(forecast_label.text, BattleText.format_forecast(state, aimed_forecast), "HUD показывает прогноз прицельного")
	expect(forecast_label.text.contains(_t(&"ui.battle.action.aimed")), "в прогнозе есть название действия")
	expect(forecast_label.text.contains(_t(&"ui.skill.firearms")), "в прогнозе есть показатель")
	expect(forecast_label.text.contains(_t(&"ui.battle.forecast.difficulty", [10])), "в прогнозе есть сложность")
	expect(forecast_label.text.contains(_t(&"ui.battle.forecast.chances", [
		int(aimed_forecast.get("success_percent", 0)),
		int(aimed_forecast.get("critical_success_percent", 0)),
		int(aimed_forecast.get("critical_failure_percent", 0)),
	])), "в прогнозе есть шансы")
	expect(not forecast_label.text.contains("%%") and not forecast_label.text.contains("%s") and not forecast_label.text.contains("%d"), "в прогнозе нет незаполненных плейсхолдеров")
	eq(board.call("get_highlight_cells", "target"), [Vector2i(7, 5)] as Array[Vector2i], "подсвечена выбранная цель")
	eq(board.call("get_highlight_cells", "los"), CombatCore.line_cells(Vector2i(4, 5), Vector2i(7, 5)), "подсвечена линия видимости")
	var aimed_highlights: Dictionary = CombatPreviewCore.highlights(state, "player", Vector2i(7, 5))
	eq(board.call("get_highlight_cells", "target_half"), aimed_highlights.get("target_half", []), "half-клетки цели из ядра")
	eq(board.call("get_highlight_cells", "target_full"), aimed_highlights.get("target_full", []), "full-клетки цели из ядра")
	eq(board.call("get_highlight_cells", "self_half"), aimed_highlights.get("self_half", []), "свои half-клетки из ядра")
	eq(board.call("get_highlight_cells", "self_full"), aimed_highlights.get("self_full", []), "свои full-клетки из ядра")

	var after_aim_click: Dictionary = battle.call("click_cell", Vector2i(7, 5))
	eq(after_aim_click, state, "выбор цели не меняет состояние до подтверждения")
	eq(battle.call("get_pending"), {
		"action": "aimed", "cell": Vector2i(7, 5), "target_id": "enemy_1",
	}, "клик по врагу выбирает цель прицельного")
	eq(confirm_button.disabled, false, "выбор цели разрешает подтверждение")
	eq(cancel_button.disabled, false, "выбор цели разрешает отмену")
	cancel_button.emit_signal("pressed")
	eq(battle.call("get_mode"), "move", "отмена возвращает режим перемещения")
	expect((battle.call("get_pending") as Dictionary).is_empty(), "отмена очищает выбор")
	eq(confirm_button.disabled, true, "после отмены подтверждение недоступно")
	eq(cancel_button.disabled, true, "после отмены отмена недоступна")
	eq(forecast_label.text, _t(&"ui.battle.forecast.none"), "после отмены прогноз очищен")
	eq(battle.call("get_state"), state, "отмена не меняет состояние")

	attack_button.emit_signal("pressed")
	eq(battle.call("get_mode"), "attack", "кнопка включает атаку")
	var attack_forecast: Dictionary = battle.call("hover_cell", Vector2i(7, 5))
	var expected_attack: Dictionary = CombatPreviewCore.forecast_shot(state, "player", "enemy_1", false)
	eq(attack_forecast, expected_attack, "прогноз атаки совпадает с ядром")
	eq(String(attack_forecast.get("action", "")), "shot", "вне контакта атака — выстрел")
	eq(int(attack_forecast.get("extra_modifier", 0)), 0, "у обычного выстрела нет −2")
	eq(int(attack_forecast.get("difficulty", 0)), 10, "сложность выстрела без укрытия 10")
	eq(forecast_label.text, BattleText.format_forecast(state, attack_forecast), "HUD показывает прогноз атаки")
	expect(forecast_label.text.contains(_t(&"ui.battle.forecast.damage", [
		int(attack_forecast.get("damage_success", 0)),
		int(attack_forecast.get("damage_crit", 0)),
	])), "в прогнозе есть урон и крит")
	eq(confirm_button.disabled, true, "до клика по цели подтверждение недоступно")

	var screen_pos: Vector2 = board.call("screen_position_of_cell", Vector2i(7, 5))
	eq(board.call("click_at_screen_position", screen_pos), Vector2i(7, 5), "клик по доске вернул клетку цели")
	eq(String((battle.call("get_pending") as Dictionary).get("action", "")), "attack", "клик по цели выбрал действие")
	eq(String((battle.call("get_pending") as Dictionary).get("target_id", "")), "enemy_1", "клик по цели выбрал врага")
	eq(confirm_button.disabled, false, "после клика можно подтвердить")
	eq(cancel_button.disabled, false, "после клика можно отменить")

	confirm_button.emit_signal("pressed")
	var after: Dictionary = battle.call("get_state")
	var player_after: Dictionary = CombatCore.get_unit(after, "player")
	eq(player_after.get("ap", 0), 1, "выстрел списал 1 AP")
	eq((after.get("log", []) as Array).size(), 1, "выстрел записан в журнал")
	var entry: Dictionary = (after.get("log", []) as Array)[0]
	eq(String(entry.get("type", "")), "shot", "запись журнала — выстрел")
	eq(String(entry.get("attacker_id", "")), "player", "стрелял игрок")
	eq(String(entry.get("target_id", "")), "enemy_1", "цель enemy_1")
	eq(bool(entry.get("aimed", true)), false, "обычный выстрел не прицельный")
	var enemy_after: Dictionary = CombatCore.get_unit(after, "enemy_1")
	eq(int(enemy_after.get("hp", 0)), maxi(0, 6 - int(entry.get("damage", 0))), "урон выстрела применён к HP цели")
	eq(battle.call("get_mode"), "move", "после подтверждения режим сброшен")
	expect((battle.call("get_pending") as Dictionary).is_empty(), "после подтверждения выбор очищен")
	eq(confirm_button.disabled, true, "после выстрела подтверждение недоступно")
	eq(cancel_button.disabled, true, "после выстрела отмена недоступна")
	eq(forecast_label.text, _t(&"ui.battle.forecast.none"), "после действия прогноз очищен")
	eq(log_label.text, BattleText.format_log(after, after.get("log", []) as Array), "журнал HUD собран из записей ядра")
	var outcome_key: StringName = StringName("check.outcome.%s" % DialogueCore.outcome_name(int(entry.get("outcome", 0))))
	var log_key: StringName = &"ui.battle.log.shot_jammed" if bool(entry.get("jammed", false)) else &"ui.battle.log.shot"
	var expected_log: String = _t(log_key, [
		_t(&"ui.battle.unit.player"),
		_t(&"ui.battle.unit.enemy_id", ["enemy_1"]),
		int(entry.get("die", 0)),
		int(entry.get("difficulty", 0)),
		_t(outcome_key),
		int(entry.get("damage", 0)),
	])
	eq(log_label.text, expected_log, "журнал боя локализован без формул")
	expect(not log_label.text.contains("="), "в журнале нет формул")
	expect(not log_label.text.contains("%"), "в журнале нет незаполненных плейсхолдеров")

	var half_state: Dictionary = battle.call("get_state")
	_mutate_unit(half_state, "player", {
		"cell": Vector2i(4, 6), "ap": 2, "jammed": false, "jammed_until_end": false,
	})
	_mutate_unit(half_state, "enemy_1", {"cell": Vector2i(8, 6), "hp": 6, "max_hp": 6})
	_mutate_unit(half_state, "enemy_2", {"cell": Vector2i(0, 0), "hp": 8, "max_hp": 8})
	battle.set("_state", half_state)
	battle.call("_apply_state")
	battle.call("select_action", "attack")
	eq(battle.call("get_mode"), "attack", "атака доступна при half-укрытии")
	var half_forecast: Dictionary = battle.call("hover_cell", Vector2i(8, 6))
	eq(String(half_forecast.get("action", "")), "shot", "атака через half-укрытие — выстрел")
	eq(int(half_forecast.get("difficulty", 0)), 12, "прогноз half-укрытия повышает сложность до 12")
	eq(int(half_forecast.get("cover_bonus", 0)), 2, "прогноз half-укрытия +2")
	eq(half_forecast, CombatPreviewCore.forecast_shot(half_state, "player", "enemy_1", false), "прогноз half-укрытия из ядра")
	eq(board.call("get_highlight_cells", "target_half"), [Vector2i(6, 6)] as Array[Vector2i], "подсвечена half-клетка цели")
	eq(board.call("get_highlight_cells", "self_half"), [Vector2i(6, 6)] as Array[Vector2i], "подсвечена своя half-клетка")
	eq((board.call("get_highlight_cells", "target_full") as Array).size(), 0, "full-клеток цели нет")
	eq((board.call("get_highlight_cells", "self_full") as Array).size(), 0, "своих full-клеток нет")
	eq(forecast_label.text, BattleText.format_forecast(half_state, half_forecast), "HUD показывает прогноз half-укрытия")
	expect(forecast_label.text.contains(_t(&"ui.battle.forecast.difficulty", [12])), "сложность 12 в прогнозе")

	var full_state: Dictionary = battle.call("get_state")
	_mutate_unit(full_state, "player", {"cell": Vector2i(4, 3), "ap": 2})
	_mutate_unit(full_state, "enemy_1", {"cell": Vector2i(6, 3), "hp": 6, "max_hp": 6})
	_mutate_unit(full_state, "enemy_2", {"cell": Vector2i(4, 1), "hp": 8, "max_hp": 8})
	battle.call("cancel_action")
	battle.set("_state", full_state)
	battle.call("_apply_state")
	battle.call("select_action", "attack")
	eq(battle.call("get_mode"), "attack", "атака доступна по другой цели")
	var blocked_forecast: Dictionary = battle.call("hover_cell", Vector2i(6, 3))
	expect(blocked_forecast.is_empty(), "полное укрытие блокирует прогноз выстрела")
	eq(forecast_label.text, _t(&"ui.battle.forecast.none"), "при блокировке LOS прогноза нет")
	var full_highlights: Dictionary = CombatPreviewCore.highlights(full_state, "player", Vector2i(6, 3))
	eq(bool(full_highlights.get("los", true)), false, "ядро фиксирует отсутствие LOS")
	eq(board.call("get_highlight_cells", "los_blocked"), CombatCore.line_cells(Vector2i(4, 3), Vector2i(6, 3)), "подсвечена заблокированная линия")
	eq((board.call("get_highlight_cells", "los") as Array).size(), 0, "зоны открытой линии нет")
	eq(board.call("get_highlight_cells", "target_full"), [Vector2i(5, 3)] as Array[Vector2i], "подсвечена full-клетка цели")
	eq(board.call("get_highlight_cells", "self_full"), [Vector2i(5, 3)] as Array[Vector2i], "подсвечена своя full-клетка")
	expect((board.call("get_highlight_cells", "target_half") as Array).is_empty(), "half-клеток цели нет")
	expect((board.call("get_highlight_cells", "self_half") as Array).is_empty(), "своих half-клеток нет")
	_free_battle(battle)
	_reset_game()


func test_battle_t014_repair_and_grenade_flows_update_hud_and_log() -> void:
	_reset_game()
	_game().call("set_actor", _test_actor(
		"preset_soldier",
		{"firearms": 3, "melee": 2, "throwing": 2, "explosives": 2, "mechanics": 3}
	))
	var battle: Node2D = _spawn_battle()
	var board: Node2D = battle.call("get_board")
	var forecast_label: Label = _label(battle, "UILayer/HUD/Column/Forecast")
	var log_label: Label = _label(battle, "UILayer/LogPanel/List/LogScroll/Log")
	var status_label: Label = _label(battle, "UILayer/HUD/Column/Status")
	var repair_button: Button = _button(battle, "UILayer/HUD/Column/Actions/Repair")
	var grenade_button: Button = _button(battle, "UILayer/HUD/Column/Actions/Grenade")
	var confirm_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Confirm")
	var restart_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Restart")

	var jam_state: Dictionary = battle.call("get_state")
	_mutate_unit(jam_state, "player", {"jammed": true, "jammed_until_end": false, "ap": 2})
	battle.set("_state", jam_state)
	battle.call("_apply_state")
	eq(repair_button.disabled, false, "починка клина доступна при клине")
	repair_button.emit_signal("pressed")
	eq(battle.call("get_mode"), "repair", "кнопка включает починку клина")
	eq(String((battle.call("get_pending") as Dictionary).get("action", "")), "repair", "починка сразу ждёт подтверждения")
	var repair_state: Dictionary = battle.call("get_state")
	var expected_repair: Dictionary = CombatPreviewCore.forecast_repair_jam(repair_state, "player")
	var repair_forecast: Dictionary = battle.call("get_forecast")
	eq(repair_forecast, expected_repair, "прогноз починки совпадает с ядром")
	eq(forecast_label.text, BattleText.format_forecast(repair_state, repair_forecast), "HUD показывает прогноз починки")
	expect(forecast_label.text.contains(_t(&"ui.battle.action.repair")), "в прогнозе починки есть название")
	expect(forecast_label.text.contains(_t(&"ui.battle.forecast.repair")), "в прогнозе починки есть эффект")
	eq(confirm_button.disabled, false, "починку можно подтвердить")
	confirm_button.emit_signal("pressed")
	var repaired_state: Dictionary = battle.call("get_state")
	var repair_log: Array = repaired_state.get("log", []) as Array
	eq(repair_log.size(), 1, "починка записана в журнал")
	var repair_entry: Dictionary = repair_log[0]
	eq(String(repair_entry.get("type", "")), "repair_jam", "запись журнала — починка")
	var repaired_player: Dictionary = CombatCore.get_unit(repaired_state, "player")
	if bool(repair_entry.get("repaired", false)):
		eq(repaired_player.get("jammed", true), false, "успешная починка снимает клин")
		eq(repaired_player.get("jammed_until_end", true), false, "успешная починка снимает вечный клин")
	elif bool(repair_entry.get("jammed_until_end", false)):
		eq(repaired_player.get("jammed_until_end", false), true, "крит. провал — клин до конца боя")
	else:
		eq(repaired_player.get("jammed", false), true, "провал оставляет клин")
	eq(battle.call("get_mode"), "move", "после починки режим сброшен")
	expect((battle.call("get_pending") as Dictionary).is_empty(), "после починки выбор очищен")
	eq(log_label.text, BattleText.format_log(repaired_state, repair_log), "журнал починки отформатирован")
	expect(not log_label.text.contains("%"), "в журнале починки нет плейсхолдеров")
	var repair_outcome: String = _t(StringName("check.outcome.%s" % DialogueCore.outcome_name(int(repair_entry.get("outcome", 0)))))
	var repair_log_key: StringName = &"ui.battle.log.repair_failed"
	if bool(repair_entry.get("jammed_until_end", false)):
		repair_log_key = &"ui.battle.log.repair_jammed"
	elif bool(repair_entry.get("repaired", false)):
		repair_log_key = &"ui.battle.log.repair_repaired_crit" if int(repair_entry.get("ap_restored", 0)) > 0 else &"ui.battle.log.repair_repaired"
	eq(log_label.text, _t(repair_log_key, [
		_t(&"ui.battle.unit.player"),
		int(repair_entry.get("die", 0)),
		int(repair_entry.get("difficulty", 0)),
		repair_outcome,
	]), "журнал починки локализован без формул")

	restart_button.emit_signal("pressed")
	var fresh: Dictionary = battle.call("get_state")
	eq(CombatCore.get_unit(fresh, "player").get("grenades", 0), 2, "перезапуск возвращает гранаты пресета")
	eq(grenade_button.disabled, false, "граната доступна")
	grenade_button.emit_signal("pressed")
	eq(battle.call("get_mode"), "grenade", "кнопка включает гранату")
	var target_cell: Vector2i = Vector2i(7, 5)
	var grenade_forecast: Dictionary = battle.call("hover_cell", target_cell)
	var expected_grenade: Dictionary = CombatPreviewCore.forecast_grenade(fresh, "player", target_cell)
	eq(grenade_forecast, expected_grenade, "прогноз гранаты совпадает с ядром")
	eq(String(grenade_forecast.get("action", "")), "grenade", "тип прогноза — граната")
	eq(grenade_forecast.get("blast_cells", null), CombatCore.grenade_blast_cells(target_cell), "клетки взрыва из ядра")
	eq(grenade_forecast.get("scatter_cells", null), CombatCore.grenade_scatter_cells(fresh, target_cell), "клетки разброса из ядра")
	eq(board.call("get_highlight_cells", "blast"), CombatCore.grenade_blast_cells(target_cell), "подсветка радиуса гранаты")
	eq(board.call("get_highlight_cells", "scatter"), CombatCore.grenade_scatter_cells(fresh, target_cell), "подсветка зоны разброса")
	eq(board.call("get_highlight_cells", "target"), [target_cell] as Array[Vector2i], "цель гранаты подсвечена")
	eq(forecast_label.text, BattleText.format_forecast(fresh, grenade_forecast), "HUD показывает прогноз гранаты")
	expect(forecast_label.text.contains(_t(&"ui.battle.action.grenade")), "в прогнозе гранаты есть название")
	expect(forecast_label.text.contains(_t(&"ui.skill.throwing")), "в прогнозе гранаты есть основной навык")
	expect(forecast_label.text.contains(_t(&"ui.skill.explosives")), "в прогнозе гранаты есть вторичный навык")
	expect(forecast_label.text.contains(_t(&"ui.battle.forecast.difficulty", [12])), "сложность гранаты в прогнозе")
	battle.call("click_cell", target_cell)
	eq(String((battle.call("get_pending") as Dictionary).get("action", "")), "grenade", "клик выбрал клетку гранаты")
	eq(confirm_button.disabled, false, "гранату можно подтвердить")
	confirm_button.emit_signal("pressed")
	var after_grenade: Dictionary = battle.call("get_state")
	var thrower: Dictionary = CombatCore.get_unit(after_grenade, "player")
	eq(thrower.get("grenades", -1), 1, "бросок списал гранату")
	eq(thrower.get("ap", -1), 0, "бросок списал 2 AP")
	var grenade_log: Array = after_grenade.get("log", []) as Array
	eq(grenade_log.size(), 1, "бросок записан в журнал")
	eq(String((grenade_log[0] as Dictionary).get("type", "")), "grenade", "запись журнала — граната")
	eq(battle.call("get_mode"), "move", "после гранаты режим сброшен")
	expect((board.call("get_highlight_kinds") as Array).is_empty(), "без AP зоны подсветки очищены")
	eq(log_label.text, BattleText.format_log(after_grenade, grenade_log), "журнал гранаты отформатирован")
	expect(not log_label.text.contains("%"), "в журнале гранаты нет плейсхолдеров")
	eq(status_label.text, _t(&"ui.battle.status.turn", [_t(&"ui.battle.unit.player"), 0, 1]), "HUD обновил AP после гранаты")
	_free_battle(battle)
	_reset_game()


func test_battle_t014_ai_turns_schedule_and_are_deterministic() -> void:
	_reset_game()
	var actor: Dictionary = _test_actor(
		"preset_soldier",
		{"firearms": 3, "melee": 2, "throwing": 2},
		["tough"]
	)
	_game().call("set_actor", actor)
	var battle: Node2D = _spawn_battle()
	var board: Node2D = battle.call("get_board")
	var status_label: Label = _label(battle, "UILayer/HUD/Column/Status")
	var end_turn_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/EndTurn")
	var move_button: Button = _button(battle, "UILayer/HUD/Column/Actions/Move")
	var attack_button: Button = _button(battle, "UILayer/HUD/Column/Actions/Attack")
	var confirm_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Confirm")
	end_turn_button.emit_signal("pressed")
	var enemy_turn: Dictionary = battle.call("get_state")
	eq(enemy_turn.get("active_unit_id", ""), "enemy_1", "конец хода сразу передаёт ход enemy_1")
	eq(bool(battle.get("_ai_scheduled")), true, "ход врага запланирован в _process")
	eq(attack_button.disabled, true, "в ход врага действия игрока недоступны")
	eq(end_turn_button.disabled, true, "в ход врага конец хода недоступен")
	eq(confirm_button.disabled, true, "в ход врага подтверждение недоступно")
	expect((board.call("get_highlight_kinds") as Array).is_empty(), "в ход врага подсветка игрока убрана")
	var after_ai: Dictionary = battle.call("run_ai_turns")
	eq(after_ai.get("active_unit_id", ""), "player", "ИИ проводит ходы врагов до игрока")
	eq(after_ai.get("round", 0), 2, "после ходов врагов раунд 2")
	eq(String(after_ai.get("status", "")), CombatCore.STATUS_ONGOING, "бой продолжается")
	eq(bool(battle.get("_ai_scheduled")), false, "после хода игрока ИИ не запланирован")
	eq(move_button.disabled, false, "игроку снова доступно движение")
	eq(end_turn_button.disabled, false, "игроку снова доступен конец хода")
	eq(confirm_button.disabled, true, "подтверждение всё ещё недоступно без выбора")
	expect((board.call("get_highlight_cells", "reachable") as Array).size() > 0, "подсветка достижимых клеток вернулась")
	var log_entries: Array = after_ai.get("log", []) as Array
	expect(log_entries.size() >= 2, "ходы врагов записаны в журнал")
	var enemy_end_turns: Dictionary = {}
	for entry_value in log_entries:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		if String(entry.get("type", "")) == "end_turn":
			enemy_end_turns[String(entry.get("from_unit_id", ""))] = true
	expect(enemy_end_turns.has("enemy_1") and enemy_end_turns.has("enemy_2"), "оба врага завершили ход через ядро")
	eq(status_label.text, _t(&"ui.battle.status.turn", [_t(&"ui.battle.unit.player"), 2, 2]), "HUD показывает новый ход игрока")
	var first_final: Dictionary = after_ai.duplicate(true)
	_free_battle(battle)

	_reset_game()
	_game().call("set_actor", actor)
	battle = _spawn_battle()
	battle.call("get_state")
	_button(battle, "UILayer/HUD/Column/Buttons/EndTurn").emit_signal("pressed")
	var second_final: Dictionary = battle.call("run_ai_turns")
	eq(second_final, first_final, "ИИ-ходы детерминированы одним seed")
	_free_battle(battle)
	_reset_game()


func test_battle_t014_terminal_state_disables_actions_and_clears_zones() -> void:
	_reset_game()
	var battle: Node2D = _spawn_battle()
	var board: Node2D = battle.call("get_board")
	expect((board.call("get_highlight_cells", "reachable") as Array).size() > 0, "в начале боя есть подсветка движения")
	var victory_state: Dictionary = battle.call("get_state")
	for unit_value in (victory_state.get("units", []) as Array):
		if String((unit_value as Dictionary).get("team", "")) == CombatCore.TEAM_ENEMY:
			(unit_value as Dictionary)["hp"] = 0
	victory_state = CombatCore.refresh_status(victory_state)
	battle.set("_state", victory_state)
	battle.call("_apply_state")
	for path in [
		"Actions/Move", "Actions/Attack", "Actions/Aimed", "Actions/Push",
		"Actions/Grenade", "Actions/Repair", "Buttons/EndTurn",
		"Buttons/Confirm", "Buttons/Cancel",
	]:
		var button: Button = _button(battle, "UILayer/HUD/Column/%s" % String(path))
		expect(button != null and button.disabled, "после победы кнопка %s заблокирована" % String(path))
	expect((board.call("get_highlight_kinds") as Array).is_empty(), "после победы зоны подсветки очищены")
	var forecast_label: Label = _label(battle, "UILayer/HUD/Column/Forecast")
	eq(forecast_label.text, _t(&"ui.battle.forecast.none"), "после победы прогноза нет")
	var log_label: Label = _label(battle, "UILayer/LogPanel/List/LogScroll/Log")
	eq(log_label.text, _t(&"ui.battle.log.empty"), "журнал на месте после победы")
	var restart_button: Button = _button(battle, "UILayer/HUD/Column/Buttons/Restart")
	expect(restart_button != null and not restart_button.disabled, "перезапуск доступен после победы")
	restart_button.emit_signal("pressed")
	var restarted: Dictionary = battle.call("get_state")
	eq(String(restarted.get("status", "")), CombatCore.STATUS_ONGOING, "перезапуск возвращает ongoing")
	eq(_button(battle, "UILayer/HUD/Column/Actions/Move").disabled, false, "после перезапуска движение доступно")
	eq(_button(battle, "UILayer/HUD/Column/Buttons/EndTurn").disabled, false, "после перезапуска конец хода доступен")
	eq(battle.call("get_mode"), "move", "после перезапуска режим перемещения")
	expect((battle.call("get_pending") as Dictionary).is_empty(), "после перезапуска выбор пуст")
	expect((board.call("get_highlight_cells", "reachable") as Array).size() > 0, "после перезапуска вернулась подсветка движения")
	_free_battle(battle)
	_reset_game()
