extends "res://tests/test_case.gd"

const Rules := preload("res://scripts/core/exploration_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")


func _open_map() -> Dictionary:
	return Rules.normalize_map({
		"id": "loc_test",
		"name_key": "loc.meridian7.name",
		"spawn": [1, 1],
		"obstacles": [],
		"interactables": [],
		"transitions": [],
	})


func _map_with_obstacles(obstacles: Array) -> Dictionary:
	return Rules.normalize_map({
		"id": "loc_test",
		"name_key": "loc.meridian7.name",
		"spawn": [1, 1],
		"obstacles": obstacles,
		"interactables": [],
		"transitions": [],
	})


func _raw_sample() -> Dictionary:
	return {
		"id": "loc_test",
		"name_key": "loc.meridian7.name",
		"spawn": [1, 1],
		"obstacles": [[2, 1], [2, 2], [2, 2], [99, 0], "bad", [1.5, 2], [2.0, 1.0]],
		"interactables": [
			{
				"id": "obj_terminal", "kind": "terminal", "cell": [1, 2], "blocking": true,
				"label_key": "loc.meridian7.terminal.label", "action": "message",
				"text_key": "loc.meridian7.terminal.text",
			},
			{
				"id": "obj_crate", "kind": "crate", "cell": [3, 1], "blocking": false,
				"label_key": "loc.meridian7.crate.label", "action": "loot",
				"item_id": "item_grenade", "count": 2,
			},
			{
				"id": "obj_dialog", "kind": "door", "cell": [0, 3],
				"label_key": "loc.meridian7.door.label", "action": "dialog",
				"scene_id": "dlg_check_demo", "text_key": "loc.meridian7.door.text",
			},
			{
				"id": "obj_battle", "kind": "body", "cell": [4, 4], "blocking": false,
				"label_key": "loc.slag_fields.body.label", "action": "battle",
				"battle_id": "battle_demo",
			},
			{
				"id": "bad_kind", "kind": "unknown", "cell": [5, 5],
				"label_key": "x", "action": "message", "text_key": "x",
			},
			{
				"id": "bad_action", "kind": "crate", "cell": [5, 6],
				"label_key": "x", "action": "teleport", "text_key": "x",
			},
			{
				"id": "bad_message", "kind": "crate", "cell": [5, 7],
				"label_key": "x", "action": "message",
			},
			{
				"id": "obj_terminal", "kind": "crate", "cell": [5, 8],
				"label_key": "x", "action": "message", "text_key": "x",
			},
			{
				"id": "on_obstacle", "kind": "crate", "cell": [2, 1],
				"label_key": "x", "action": "message", "text_key": "x",
			},
			{
				"id": "on_object_cell", "kind": "crate", "cell": [3, 1],
				"label_key": "x", "action": "message", "text_key": "x",
			},
		],
		"transitions": [
			{
				"id": "exit_a", "cell": [5, 5], "to": "loc_other", "spawn": [0, 0],
				"label_key": "loc.meridian7.exit.slag",
			},
			{
				"id": "exit_dup_cell", "cell": [5, 5], "to": "loc_other", "spawn": [0, 1],
				"label_key": "loc.meridian7.exit.slag",
			},
			{
				"id": "exit_obstacle", "cell": [2, 2], "to": "loc_other", "spawn": [0, 0],
				"label_key": "loc.meridian7.exit.slag",
			},
			{
				"id": "exit_object", "cell": [3, 1], "to": "loc_other", "spawn": [0, 0],
				"label_key": "loc.meridian7.exit.slag",
			},
			{
				"id": "exit_bad_spawn", "cell": [6, 0], "to": "loc_other", "spawn": [99, 0],
				"label_key": "loc.meridian7.exit.slag",
			},
			"bad",
		],
	}


func test_parse_cell_accepts_arrays_and_vectors_only_integral() -> void:
	eq(Rules.parse_cell([3, 4]), Vector2i(3, 4), "массив [x, y]")
	eq(Rules.parse_cell([3.0, 4.0]), Vector2i(3, 4), "целые float из JSON")
	eq(Rules.parse_cell(Vector2i(1, 2)), Vector2i(1, 2), "Vector2i")
	eq(Rules.parse_cell([1.5, 2]), GridCore.INVALID_CELL, "нецелая координата")
	eq(Rules.parse_cell([1]), GridCore.INVALID_CELL, "массив не из двух элементов")
	eq(Rules.parse_cell("1,2"), GridCore.INVALID_CELL, "строка не клетка")
	eq(Rules.parse_cell(null), GridCore.INVALID_CELL, "null не клетка")
	eq(Rules.parse_cell([true, 2]), GridCore.INVALID_CELL, "bool не число")
	eq(Rules.cell_to_array(Vector2i(7, 8)), [7, 8], "обратное преобразование в массив")


func test_normalize_map_skips_invalid_and_dedupes() -> void:
	var map: Dictionary = Rules.normalize_map(_raw_sample())
	eq(map["id"], "loc_test", "id карты")
	eq(map["name_key"], "loc.meridian7.name", "ключ названия")
	eq(map["spawn"], Vector2i(1, 1), "spawn")
	eq(map["obstacles"], [Vector2i(2, 1), Vector2i(2, 2)] as Array, "препятствия: уникальные, в границах, целые")
	eq(map["interactables"].size(), 4, "только валидные уникальные объекты")
	var ids: Array = []
	for item in map["interactables"]:
		ids.append(String(item["id"]))
	eq(ids, ["obj_terminal", "obj_crate", "obj_dialog", "obj_battle"] as Array, "id объектов в порядке данных")
	var terminal: Dictionary = map["interactables"][0]
	eq(terminal["kind"], "terminal", "вид объекта")
	eq(terminal["cell"], Vector2i(1, 2), "клетка объекта")
	eq(terminal["blocking"], true, "blocking по умолчанию true")
	eq(terminal["action"], "message", "действие message")
	eq(terminal["text_key"], "loc.meridian7.terminal.text", "текст message")
	var crate: Dictionary = map["interactables"][1]
	eq(crate["blocking"], false, "неблокирующий объект")
	eq(crate["item_id"], "item_grenade", "item_id лута")
	eq(crate["count"], 2, "количество лута")
	var dialog: Dictionary = map["interactables"][2]
	eq(dialog["scene_id"], "dlg_check_demo", "сцена диалога")
	eq(dialog["text_key"], "loc.meridian7.door.text", "необязательный текст диалога сохранён")
	var battle: Dictionary = map["interactables"][3]
	eq(battle["battle_id"], "battle_demo", "id боя")
	eq(map["transitions"].size(), 1, "только валидный уникальный переход")
	eq(map["transitions"][0]["id"], "exit_a", "id перехода")
	eq(map["transitions"][0]["to"], "loc_other", "цель перехода")
	eq(map["transitions"][0]["spawn"], Vector2i(0, 0), "spawn перехода")
	var empty: Dictionary = Rules.normalize_map({})
	eq(empty["spawn"], GridCore.INVALID_CELL, "без spawn — INVALID_CELL")
	eq(empty["obstacles"], [] as Array, "без препятствий")
	eq(empty["interactables"], [] as Array, "без объектов")
	eq(empty["transitions"], [] as Array, "без переходов")


func test_create_state_spawn_priority_and_fallback() -> void:
	var map: Dictionary = _map_with_obstacles([[1, 1], [0, 0]])
	var state: Dictionary = Rules.create_state("loc_test", map)
	eq(state["location_id"], "loc_test", "id локации в состоянии")
	eq(state["player_cell"], Vector2i(1, 0), "spawn карты занят — первая свободная клетка по строкам")
	eq(state["used_objects"], [] as Array, "использованных объектов нет")
	var custom: Dictionary = Rules.create_state("loc_test", _open_map(), [4, 5])
	eq(custom["player_cell"], Vector2i(4, 5), "явный spawn имеет приоритет")
	var blocked_custom: Dictionary = Rules.create_state("loc_test", map, [1, 1])
	eq(blocked_custom["player_cell"], Vector2i(1, 0), "занятый явный spawn откатывается к spawn карты/поиску")
	var object_map: Dictionary = Rules.normalize_map({
		"id": "loc_test",
		"name_key": "loc.meridian7.name",
		"spawn": [2, 2],
		"interactables": [{
			"id": "blocker", "kind": "crate", "cell": [2, 2], "blocking": true,
			"label_key": "loc.meridian7.crate.label", "action": "message",
			"text_key": "loc.meridian7.crate.text",
		}],
	})
	var state2: Dictionary = Rules.create_state("loc_test", object_map)
	eq(state2["player_cell"], Vector2i(0, 0), "блокирующий объект на spawn — первая свободная клетка")


func test_reachable_cells_bfs_order_and_blocking() -> void:
	var open: Dictionary = _open_map()
	var reachable: Array[Vector2i] = Rules.reachable_cells(open, Vector2i(1, 1))
	eq(reachable.size(), 143, "все клетки 12×12 кроме стартовой")
	eq(
		reachable.slice(0, 4),
		[Vector2i(1, 0), Vector2i(2, 1), Vector2i(1, 2), Vector2i(0, 1)] as Array,
		"порядок BFS: С, В, Ю, З"
	)
	expect(not reachable.has(Vector2i(1, 1)), "стартовая клетка не входит в достижимые")
	var map: Dictionary = Rules.normalize_map({
		"id": "loc_test",
		"name_key": "loc.meridian7.name",
		"spawn": [1, 1],
		"obstacles": [[2, 1]],
		"interactables": [
			{
				"id": "wall", "kind": "crate", "cell": [1, 2], "blocking": true,
				"label_key": "loc.meridian7.crate.label", "action": "message",
				"text_key": "loc.meridian7.crate.text",
			},
			{
				"id": "flat", "kind": "tracks", "cell": [0, 1], "blocking": false,
				"label_key": "loc.slag_fields.tracks.label", "action": "message",
				"text_key": "loc.slag_fields.tracks.text",
			},
		],
	})
	var blocked_reachable: Array[Vector2i] = Rules.reachable_cells(map, Vector2i(1, 1))
	expect(not blocked_reachable.has(Vector2i(2, 1)), "препятствие непроходимо")
	expect(not blocked_reachable.has(Vector2i(1, 2)), "блокирующий объект непроходим")
	expect(blocked_reachable.has(Vector2i(0, 1)), "неблокирующий объект проходим")
	expect(Rules.is_blocked(map, Vector2i(2, 1)), "препятствие блокирует")
	expect(Rules.is_blocked(map, Vector2i(1, 2)), "блокирующий объект блокирует")
	expect(Rules.is_blocked(map, Vector2i(-1, 0)), "вне сетки блокирует")
	expect(Rules.is_blocked(map, Vector2i(12, 0)), "вне сетки по x блокирует")
	expect(not Rules.is_blocked(map, Vector2i(0, 1)), "неблокирующий объект не блокирует")
	expect(Rules.reachable_cells(map, Vector2i(2, 1)).is_empty(), "из заблокированной клетки достижимых нет")
	expect(Rules.reachable_cells(map, GridCore.INVALID_CELL).is_empty(), "вне сетки достижимых нет")


func test_find_path_shortest_deterministic_and_blocked() -> void:
	var map: Dictionary = _map_with_obstacles([[2, 1], [2, 2], [3, 1], [4, 1], [5, 1]])
	var path: Array[Vector2i] = Rules.find_path(map, Vector2i(1, 1), Vector2i(6, 1))
	eq(path.size(), 7, "обход стены по кратчайшему пути")
	eq(path.back(), Vector2i(6, 1), "цель — последняя клетка пути")
	expect(not path.has(Vector2i(1, 1)), "старт не входит в путь")
	for cell in path:
		expect(not Rules.is_blocked(map, cell), "путь не проходит через блокировки: %s" % str(cell))
	eq(
		Rules.find_path(map, Vector2i(1, 1), Vector2i(1, 1)),
		[] as Array[Vector2i],
		"путь в ту же клетку пуст"
	)
	eq(
		Rules.find_path(map, Vector2i(1, 1), Vector2i(2, 1)),
		[] as Array[Vector2i],
		"путь в препятствие пуст"
	)
	eq(
		Rules.find_path(map, Vector2i(1, 1), Vector2i(99, 99)),
		[] as Array[Vector2i],
		"путь вне сетки пуст"
	)
	expect(Rules.can_move_to(map, Vector2i(1, 1), Vector2i(6, 1)), "достижимая клетка")
	expect(not Rules.can_move_to(map, Vector2i(1, 1), Vector2i(1, 1)), "своя клетка не цель")
	expect(not Rules.can_move_to(map, Vector2i(1, 1), Vector2i(2, 1)), "заблокированная клетка не цель")
	var wall: Array = []
	for y in range(12):
		wall.append([2, y])
	var walled: Dictionary = _map_with_obstacles(wall)
	eq(
		Rules.find_path(walled, Vector2i(1, 1), Vector2i(3, 1)),
		[] as Array[Vector2i],
		"через стену пути нет"
	)


func test_move_to_step_and_direction_mapping() -> void:
	var map: Dictionary = _map_with_obstacles([[2, 3], [0, 2]])
	var state: Dictionary = Rules.create_state("loc_test", map, [2, 2])
	var moved: Dictionary = Rules.move_to(state, map, Vector2i(4, 4))
	eq(moved["player_cell"], Vector2i(4, 4), "move_to переносит в достижимую клетку")
	eq(state["player_cell"], Vector2i(2, 2), "исходное состояние не мутируется")
	eq(Rules.move_to(state, map, Vector2i(2, 3)), state, "в препятствие — равная копия")
	eq(Rules.move_to(state, map, Vector2i(2, 2)), state, "в свою клетку — равная копия")
	eq(Rules.move_to(state, map, Vector2i(99, 0)), state, "вне сетки — равная копия")
	eq(Rules.direction_offset("up"), Vector2i(-1, 0), "up = вверх-влево")
	eq(Rules.direction_offset("right"), Vector2i(0, -1), "right = вверх-вправо")
	eq(Rules.direction_offset("down"), Vector2i(1, 0), "down = вниз-вправо")
	eq(Rules.direction_offset("left"), Vector2i(0, 1), "left = вниз-влево")
	eq(Rules.direction_offset("unknown"), Vector2i.ZERO, "неизвестное направление")
	eq(Rules.step(state, map, "up")["player_cell"], Vector2i(1, 2), "шаг вверх")
	eq(Rules.step(state, map, "right")["player_cell"], Vector2i(2, 1), "шаг вправо")
	eq(Rules.step(state, map, "down")["player_cell"], Vector2i(3, 2), "шаг вниз")
	eq(Rules.step(state, map, "left")["player_cell"], Vector2i(2, 2), "шаг влево в препятствие — без движения")
	var open_edge: Dictionary = Rules.create_state("loc_test", _open_map(), [0, 0])
	eq(Rules.step(open_edge, _open_map(), "up")["player_cell"], Vector2i(0, 0), "шаг за верхний край — без движения")
	var edge: Dictionary = Rules.create_state("loc_test", map, [0, 1])
	eq(Rules.step(edge, map, "up")["player_cell"], Vector2i(0, 1), "упор в край сетки")
	eq(Rules.step(state, map, "unknown"), state, "неизвестное направление — без движения")


func test_transition_and_change_location_preserves_used() -> void:
	var map: Dictionary = Rules.normalize_map({
		"id": "loc_test",
		"name_key": "loc.meridian7.name",
		"spawn": [1, 1],
		"transitions": [{
			"id": "exit_a", "cell": [5, 5], "to": "loc_other", "spawn": [2, 2],
			"label_key": "loc.meridian7.exit.slag",
		}],
	})
	var transition: Dictionary = Rules.transition_at(map, Vector2i(5, 5))
	eq(transition.get("to", ""), "loc_other", "переход найден")
	eq(transition.get("spawn", GridCore.INVALID_CELL), Vector2i(2, 2), "spawn перехода")
	eq(Rules.transition_at(map, Vector2i(4, 5)), {}, "в другой клетке перехода нет")
	eq(Rules.transition_cells(map), [Vector2i(5, 5)] as Array[Vector2i], "клетки переходов")
	var state: Dictionary = Rules.create_state("loc_test", map)
	state["used_objects"] = ["obj_a"]
	var other: Dictionary = _open_map()
	var changed: Dictionary = Rules.change_location(state, "loc_other", other, [3, 4])
	eq(changed["location_id"], "loc_other", "локация изменена")
	eq(changed["player_cell"], Vector2i(3, 4), "spawn перехода применён")
	eq(changed["used_objects"], ["obj_a"] as Array, "использованные объекты сохранены")
	eq(state["location_id"], "loc_test", "исходное состояние не изменено")
	var fallback: Dictionary = Rules.change_location(state, "loc_other", _map_with_obstacles([[3, 4]]), [3, 4])
	eq(fallback["player_cell"], Vector2i(1, 1), "занятый spawn падает к spawn карты")


func test_interactables_nearby_priority_used_and_blocking() -> void:
	var map: Dictionary = Rules.normalize_map({
		"id": "loc_test",
		"name_key": "loc.meridian7.name",
		"spawn": [1, 1],
		"interactables": [
			{
				"id": "here", "kind": "tracks", "cell": [1, 1], "blocking": false,
				"label_key": "loc.slag_fields.tracks.label", "action": "message",
				"text_key": "loc.slag_fields.tracks.text",
			},
			{
				"id": "north", "kind": "terminal", "cell": [1, 0], "blocking": true,
				"label_key": "loc.meridian7.terminal.label", "action": "message",
				"text_key": "loc.meridian7.terminal.text",
			},
			{
				"id": "east", "kind": "crate", "cell": [2, 1], "blocking": true,
				"label_key": "loc.meridian7.crate.label", "action": "message",
				"text_key": "loc.meridian7.crate.text",
			},
		],
	})
	var state: Dictionary = Rules.create_state("loc_test", map)
	var available: Dictionary = Rules.available_interactable(state, map)
	eq(available.get("id", ""), "here", "объект на клетке игрока в приоритете")
	expect(not Rules.is_blocked(map, Vector2i(1, 1)), "неблокирующий объект не блокирует клетку")
	expect(Rules.is_blocked(map, Vector2i(1, 0)), "блокирующий объект блокирует клетку")
	var first: Dictionary = Rules.interact(state, map)
	eq(first["outcome"].get("type", ""), "message", "исход message")
	eq(first["state"]["used_objects"], ["here"] as Array, "объект помечен использованным")
	eq(state["used_objects"], [] as Array, "вход не мутирован")
	var next: Dictionary = Rules.available_interactable(first["state"], map)
	eq(next.get("id", ""), "north", "после использования — следующий по порядку С, В, Ю, З")
	expect(Rules.is_blocked(map, Vector2i(1, 0)), "использованный блокирующий объект всё ещё блокирует")
	var second: Dictionary = Rules.interact(first["state"], map)
	eq(second["outcome"].get("object_id", ""), "north", "взаимодействие с северным объектом")
	var third: Dictionary = Rules.interact(second["state"], map)
	eq(third["outcome"].get("object_id", ""), "east", "взаимодействие с восточным объектом")
	var none: Dictionary = Rules.interact(third["state"], map)
	eq(none["outcome"], {}, "рядом больше нет объектов — пустой исход")
	eq(none["state"], third["state"], "без объекта состояние — равная копия")
	eq(
		Rules.interactable_cells(map, third["state"]["used_objects"]),
		[] as Array[Vector2i],
		"подсветка неиспользованных объектов пуста"
	)
	var far_state: Dictionary = Rules.create_state("loc_test", map, [8, 8])
	eq(Rules.available_interactable(far_state, map), {}, "вдали объектов рядом нет")


func test_interact_outcome_types() -> void:
	var map: Dictionary = Rules.normalize_map(_raw_sample())
	expect(not map["interactables"].is_empty(), "нормализованная карта содержит объекты")
	var cases: Array = [
		{"player": [1, 3], "object": "obj_terminal", "type": "message", "extra": {"text_key": "loc.meridian7.terminal.text"}},
		{"player": [4, 1], "object": "obj_crate", "type": "loot", "extra": {"item_id": "item_grenade", "count": 2}},
		{"player": [0, 4], "object": "obj_dialog", "type": "dialog", "extra": {"scene_id": "dlg_check_demo", "text_key": "loc.meridian7.door.text"}},
		{"player": [5, 4], "object": "obj_battle", "type": "battle", "extra": {"battle_id": "battle_demo"}},
	]
	for case_value in cases:
		var case_data: Dictionary = case_value
		var state: Dictionary = Rules.create_state("loc_test", map, case_data["player"])
		var result: Dictionary = Rules.interact(state, map)
		var outcome: Dictionary = result["outcome"]
		eq(outcome.get("type", ""), case_data["type"], "тип исхода %s" % String(case_data["type"]))
		eq(outcome.get("object_id", ""), case_data["object"], "id объекта в исходе")
		expect(outcome.has("kind"), "вид объекта в исходе")
		expect(outcome.has("cell"), "клетка объекта в исходе")
		expect(outcome.has("label_key"), "ключ подписи в исходе")
		var extra: Dictionary = case_data["extra"]
		for key in extra.keys():
			eq(outcome.get(key), extra[key], "поле %s исхода" % String(key))
		if case_data["type"] == "battle":
			expect(not outcome.has("text_key"), "необязательный текст не добавлен пустым")
	var loot_state: Dictionary = Rules.create_state("loc_test", map, [4, 1])
	var loot_result: Dictionary = Rules.interact(loot_state, map)
	eq(loot_result["state"]["used_objects"], ["obj_crate"] as Array, "лут помечен использованным")
	eq(loot_result["outcome"]["count"], 2, "количество предметов")
