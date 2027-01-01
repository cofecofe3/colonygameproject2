extends "res://tests/test_case.gd"

const ExplorationCore := preload("res://scripts/core/exploration_rules.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const EXPLORATION_SCENE := preload("res://scenes/world/exploration.tscn")


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func _spawn_exploration() -> Node2D:
	var scene: Node2D = EXPLORATION_SCENE.instantiate()
	_root().add_child(scene)
	scene.call("get_state")
	return scene


func _free_scene(scene: Node) -> void:
	if is_instance_valid(scene):
		scene.free()


func _route_step_to(scene: Node2D, target_id: String) -> void:
	var state: Dictionary = scene.call("get_state")
	var map: Dictionary = scene.call("get_map")
	var transition: Dictionary = {}
	for transition_value in map["transitions"]:
		if String((transition_value as Dictionary).get("to", "")) == target_id:
			transition = transition_value
			break
	expect(not transition.is_empty(), "переход %s -> %s найден" % [String(state.get("location_id", "")), target_id])
	if transition.is_empty():
		return
	scene.call("move_to_cell", transition["cell"])
	var after: Dictionary = scene.call("get_state")
	eq(after.get("location_id", ""), target_id, "сцена перешла в %s" % target_id)
	eq(after.get("player_cell", GridCore.INVALID_CELL), transition["spawn"], "игрок прибыл в spawn %s" % target_id)


func test_exploration_scene_structure_ysort_and_initial_state() -> void:
	var scene: Node2D = _spawn_exploration()
	var board: Node2D = scene.call("get_board") as Node2D
	expect(board != null, "MapBoard найден")
	var ground: TileMapLayer = board.get_node("Ground") as TileMapLayer
	var entities: Node2D = board.get_node("Entities") as Node2D
	var objects: TileMapLayer = entities.get_node("Objects") as TileMapLayer
	eq(ground.tile_set.tile_shape, TileSet.TILE_SHAPE_ISOMETRIC, "изометрия карты")
	eq(ground.tile_set.tile_size, Vector2i(32, 16), "тайл 32×16")
	eq(ground.get_used_rect(), Rect2i(0, 0, 12, 12), "земля 12×12")
	eq(ground.y_sort_enabled, false, "земля вне Y-sort")
	eq(entities.y_sort_enabled, true, "Entities в Y-sort")
	eq(objects.y_sort_enabled, true, "Objects в Y-sort")
	expect(not entities.is_ancestor_of(ground), "земля не под Entities")
	eq(objects.get_parent(), entities, "слой Objects под Entities")

	var state: Dictionary = scene.call("get_state")
	eq(state.get("location_id", ""), "loc_meridian7", "старт в Меридиан-7")
	var map: Dictionary = scene.call("get_map")
	eq(state.get("player_cell", GridCore.INVALID_CELL), map["spawn"], "игрок на spawn карты")
	eq(state.get("used_objects", []), [] as Array, "использованных объектов нет")

	var player: Node2D = board.call("get_player_marker") as Node2D
	expect(player != null, "маркер игрока создан")
	eq(player.get_parent(), entities, "игрок под Y-sort Entities")
	eq(player.position, board.call("cell_center", map["spawn"]), "игрок в центре клетки spawn")
	var props: Array = board.call("get_object_nodes")
	var exits: Array = board.call("get_exit_nodes")
	eq(props.size(), (map["interactables"] as Array).size(), "по пропсу на интерактивный объект")
	eq(exits.size(), (map["transitions"] as Array).size(), "по маркеру на переход")
	for prop_value in props:
		var prop: Node2D = prop_value as Node2D
		eq(prop.get_parent(), entities, "пропс под Y-sort Entities")
		var cell: Vector2i = prop.get_meta("cell")
		eq(prop.position, board.call("cell_center", cell), "пропс в центре клетки %s" % str(cell))
	for exit_value in exits:
		var exit_marker: Node2D = exit_value as Node2D
		eq(exit_marker.get_parent(), entities, "маркер перехода под Y-sort Entities")
	var obstacle_cells: Array = board.call("get_obstacle_cells")
	eq(obstacle_cells.size(), (map["obstacles"] as Array).size(), "слой Objects заполнен препятствиями")
	for obstacle in map["obstacles"]:
		expect(objects.get_cell_source_id(obstacle) != -1, "препятствие на слое: %s" % str(obstacle))

	var kinds: Array[String] = board.call("get_highlight_kinds")
	expect(kinds.has("interactable"), "подсвечены интерактивные объекты")
	expect(kinds.has("transition"), "подсвечены переходы")
	eq(board.call("get_highlight_cells", "interactable"), ExplorationCore.interactable_cells(map, []), "клетки объектов в подсветке")
	eq(board.call("get_highlight_cells", "transition"), ExplorationCore.transition_cells(map), "клетки переходов в подсветке")

	var hud: CanvasLayer = scene.call("get_hud") as CanvasLayer
	expect(hud != null, "HUD создан")
	var location_label: Label = hud.get_node("InfoPanel/Column/Location") as Label
	expect(location_label != null, "заголовок локации в HUD")
	if location_label != null:
		eq(
			location_label.text,
			Loc.t(&"ui.explore.title", [Loc.t(&"loc.meridian7.name")]),
			"HUD показывает название локации"
		)
	var hint_label: Label = hud.get_node("InfoPanel/Column/Hint") as Label
	if hint_label != null:
		eq(hint_label.text, Loc.t(&"ui.explore.hint"), "подсказка управления в HUD")
	var prompt_label: Label = hud.get_node("ActionPanel/Column/Prompt") as Label
	if prompt_label != null:
		eq(prompt_label.text, Loc.t(&"ui.explore.prompt.none"), "рядом нет объекта — prompt.none")
	var interact_button: Button = hud.get_node("ActionPanel/Column/Interact") as Button
	if interact_button != null:
		expect(interact_button.disabled, "кнопка взаимодействия выключена вдали от объектов")
	_free_scene(scene)


func test_exploration_movement_wasd_click_and_blocking() -> void:
	var scene: Node2D = _spawn_exploration()
	var board: Node2D = scene.call("get_board") as Node2D
	var map: Dictionary = scene.call("get_map")

	scene.call("move_direction", "down")
	var state: Dictionary = scene.call("get_state")
	eq(state["player_cell"], Vector2i(3, 9), "WASD: шаг down")
	eq(board.call("get_player_cell"), Vector2i(3, 9), "маркер игрока обновлён")
	eq(board.call("get_player_marker").position, board.call("cell_center", Vector2i(3, 9)), "маркер в центре клетки")

	scene.call("move_direction", "unknown")
	eq(scene.call("get_state")["player_cell"], Vector2i(3, 9), "неизвестное направление — без движения")
	var obstacle: Vector2i = map["obstacles"][0]
	scene.call("move_to_cell", obstacle)
	eq(scene.call("get_state")["player_cell"], Vector2i(3, 9), "клик по препятствию — без движения")
	scene.call("move_to_cell", Vector2i(99, 99))
	eq(scene.call("get_state")["player_cell"], Vector2i(3, 9), "клик вне сетки — без движения")

	scene.call("move_to_cell", Vector2i(8, 9))
	state = scene.call("get_state")
	eq(state["player_cell"], Vector2i(8, 9), "клик по достижимой клетке переносит игрока")
	eq(board.call("get_player_cell"), Vector2i(8, 9), "маркер на новой клетке")
	eq(board.call("get_highlight_cells", "transition"), ExplorationCore.transition_cells(map), "подсветка переходов сохраняется")
	_free_scene(scene)


func test_exploration_interaction_prompt_button_and_used_objects() -> void:
	var scene: Node2D = _spawn_exploration()
	var board: Node2D = scene.call("get_board") as Node2D
	var hud: CanvasLayer = scene.call("get_hud") as CanvasLayer
	var prompt_label: Label = hud.get_node("ActionPanel/Column/Prompt") as Label
	var status_label: Label = hud.get_node("InfoPanel/Column/Status") as Label
	var interact_button: Button = hud.get_node("ActionPanel/Column/Interact") as Button
	var outcomes: Array = []
	scene.connect(&"interaction_outcome", func(outcome: Dictionary) -> void: outcomes.append(outcome))

	scene.call("move_to_cell", Vector2i(5, 8))
	var available: Dictionary = scene.call("get_available_interaction")
	eq(available.get("id", ""), "m7_terminal", "рядом с игроком терминал")
	eq(board.call("get_highlight_cells", "usable"), [Vector2i(5, 7)] as Array[Vector2i], "подсвечен доступный объект")
	if prompt_label != null:
		eq(
			prompt_label.text,
			Loc.t(&"ui.explore.prompt", [Loc.t(&"loc.meridian7.terminal.label")]),
			"prompt показывает название объекта"
		)
	if interact_button != null:
		expect(not interact_button.disabled, "кнопка взаимодействия активна рядом с объектом")
		interact_button.emit_signal(&"pressed")
	var state: Dictionary = scene.call("get_state")
	eq(state.get("used_objects", []), ["m7_terminal"] as Array, "объект помечен использованным")
	eq(outcomes.size(), 1, "сигнал interaction_outcome один")
	eq(outcomes[0].get("type", ""), "message", "тип исхода message")
	eq(outcomes[0].get("object_id", ""), "m7_terminal", "id объекта в исходе")
	eq(outcomes[0].get("text_key", ""), "loc.meridian7.terminal.text", "текст исхода")
	if status_label != null:
		eq(status_label.text, Loc.t(&"loc.meridian7.terminal.text"), "статус HUD показывает текст объекта")
		expect(status_label.visible, "статус HUD видим")
	eq(scene.call("get_available_interaction").get("id", ""), "m7_crate", "рядом остался ящик")
	if prompt_label != null:
		eq(
			prompt_label.text,
			Loc.t(&"ui.explore.prompt", [Loc.t(&"loc.meridian7.crate.label")]),
			"prompt переключился на соседний объект"
		)
	if interact_button != null:
		expect(not interact_button.disabled, "кнопка активна для соседнего объекта")
	eq(board.call("get_highlight_cells", "usable"), [Vector2i(6, 8)] as Array[Vector2i], "usable подсветка на ящике")
	expect(
		not (board.call("get_highlight_cells", "interactable") as Array[Vector2i]).has(Vector2i(5, 7)),
		"использованный объект убран из подсветки"
	)
	scene.call("move_to_cell", Vector2i(3, 9))
	if prompt_label != null:
		eq(prompt_label.text, Loc.t(&"ui.explore.prompt.none"), "вдали от объектов prompt.none")
	if interact_button != null:
		expect(interact_button.disabled, "кнопка выключена вдали от объектов")
	eq(board.call("get_highlight_cells", "usable"), [] as Array[Vector2i], "usable подсветка снята")
	var repeated: Dictionary = scene.call("interact")
	eq(repeated, {}, "вдали от объектов взаимодействие — пустой исход")
	eq(outcomes.size(), 1, "сигнал не повторяется")

	scene.call("move_to_cell", Vector2i(6, 7))
	eq(scene.call("get_available_interaction").get("id", ""), "m7_crate", "рядом с ящиком доступен ящик")
	scene.call("click_cell", Vector2i(6, 8))
	state = scene.call("get_state")
	expect((state["used_objects"] as Array).has("m7_crate"), "клик по объекту рядом — взаимодействие")
	eq(outcomes.back().get("object_id", ""), "m7_crate", "клик по объекту дал исход ящика")
	_free_scene(scene)


func test_exploration_outcome_dispatch_signals_without_side_effects() -> void:
	var scene: Node2D = _spawn_exploration()
	scene.set("_maps", {
		"loc_test_custom": ExplorationCore.normalize_map({
			"id": "loc_test_custom",
			"name_key": "loc.meridian7.name",
			"spawn": [1, 1],
			"interactables": [
				{
					"id": "custom_dialog", "kind": "door", "cell": [1, 0],
					"label_key": "loc.meridian7.door.label", "action": "dialog",
					"scene_id": "dlg_missing_scene",
				},
				{
					"id": "custom_battle", "kind": "body", "cell": [2, 1],
					"label_key": "loc.slag_fields.body.label", "action": "battle",
					"battle_id": "battle_demo",
				},
				{
					"id": "custom_loot", "kind": "crate", "cell": [1, 2],
					"label_key": "loc.meridian7.crate.label", "action": "loot",
					"item_id": "item_grenade", "count": 2,
				},
			],
		}),
	})
	var dialogs: Array = []
	var battles: Array = []
	var loots: Array = []
	scene.connect(&"dialog_requested", func(scene_id: String) -> void: dialogs.append(scene_id))
	scene.connect(&"battle_requested", func(battle_id: String) -> void: battles.append(battle_id))
	scene.connect(&"loot_requested", func(item_id: String, count: int) -> void: loots.append([item_id, count]))

	var started: Dictionary = scene.call("start_exploration", "loc_test_custom", null)
	eq(started.get("location_id", ""), "loc_test_custom", "кастомная локация запущена")
	var dialog_outcome: Dictionary = scene.call("interact")
	eq(dialog_outcome.get("type", ""), "dialog", "dialog-исход")
	eq(dialogs, ["dlg_missing_scene"] as Array, "сигнал dialog_requested")
	var view: Dictionary = scene.call("get_view")
	eq(view.get("status_key", ""), "ui.explore.status.dialog_unavailable", "отсутствующий диалог отмечен статусом")

	scene.call("start_exploration", "loc_test_custom", [3, 1])
	var battle_outcome: Dictionary = scene.call("interact")
	eq(battle_outcome.get("type", ""), "battle", "исход battle")
	eq(battles, ["battle_demo"] as Array, "сигнал battle_requested")
	view = scene.call("get_view")
	eq(view.get("status_key", ""), "ui.explore.status.battle", "статус боя")
	eq(view.get("status_args", []), ["battle_demo"] as Array, "аргументы статуса боя")

	scene.call("start_exploration", "loc_test_custom", [0, 2])
	var loot_outcome: Dictionary = scene.call("interact")
	eq(loot_outcome.get("type", ""), "loot", "исход loot")
	eq(loots, [["item_grenade", 2]] as Array, "сигнал loot_requested с количеством")
	view = scene.call("get_view")
	eq(view.get("status_key", ""), "ui.explore.status.loot", "статус лута без текста")
	_free_scene(scene)


func test_exploration_scene_route_all_locations_and_back() -> void:
	var scene: Node2D = _spawn_exploration()
	var board: Node2D = scene.call("get_board") as Node2D
	var hud: CanvasLayer = scene.call("get_hud") as CanvasLayer
	var location_label: Label = hud.get_node("InfoPanel/Column/Location") as Label
	var entered: Array = []
	scene.connect(&"location_changed", func(location_id: String) -> void: entered.append(location_id))
	var maps: Dictionary = WorldData.load_maps()
	var route: Array[String] = [
		"loc_slag_fields",
		"loc_covenant_camp",
		"loc_scorpion_nest",
		"loc_covenant_camp",
		"loc_slag_fields",
		"loc_meridian7",
	]
	for target_id in route:
		_route_step_to(scene, target_id)
		var state: Dictionary = scene.call("get_state")
		eq(state.get("location_id", ""), target_id, "состояние: локация %s" % target_id)
		var map: Dictionary = maps[target_id]
		eq(scene.call("get_map").get("id", ""), target_id, "карта в сцене обновлена: %s" % target_id)
		eq(board.call("get_player_cell"), state["player_cell"], "маркер игрока на клетке прибытия")
		eq((board.call("get_object_nodes") as Array).size(), (map["interactables"] as Array).size(), "объекты перестроены под %s" % target_id)
		eq((board.call("get_exit_nodes") as Array).size(), (map["transitions"] as Array).size(), "переходы перестроены под %s" % target_id)
		eq((board.call("get_obstacle_cells") as Array).size(), (map["obstacles"] as Array).size(), "препятствия перестроены под %s" % target_id)
		eq(
			board.call("get_highlight_cells", "interactable"),
			ExplorationCore.interactable_cells(map, []),
			"подсветка объектов %s" % target_id
		)
		if location_label != null:
			eq(
				location_label.text,
				Loc.t(&"ui.explore.title", [Loc.t(StringName(String(map["name_key"])))]),
				"HUD показывает %s" % target_id
			)
		var transition_back: Dictionary = ExplorationCore.transition_at(map, state["player_cell"])
		expect(transition_back.is_empty(), "на клетке прибытия нет перехода %s" % target_id)
	eq(entered, route, "сигналы location_changed по маршруту")
	eq(scene.call("get_state").get("location_id", ""), "loc_meridian7", "вернулись в Меридиан-7")
	var reset: Dictionary = scene.call("start_exploration")
	eq(reset.get("player_cell", GridCore.INVALID_CELL), maps["loc_meridian7"]["spawn"], "start_exploration сбрасывает к spawn")
	eq(reset.get("used_objects", []), [] as Array, "start_exploration очищает использованные объекты")
	_free_scene(scene)


func test_exploration_unhandled_input_keys_and_mouse_click() -> void:
	var scene: Node2D = _spawn_exploration()
	var board: Node2D = scene.call("get_board") as Node2D
	var start_cell: Vector2i = scene.call("get_state")["player_cell"]
	var key_event := InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_S
	board.call("_unhandled_input", key_event)
	eq(scene.call("get_state")["player_cell"], start_cell + Vector2i(1, 0), "клавиша S — шаг down")
	key_event = InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_W
	board.call("_unhandled_input", key_event)
	eq(scene.call("get_state")["player_cell"], start_cell, "клавиша W — шаг up")

	var target := Vector2i(4, 9)
	var screen_pos: Vector2 = board.call("screen_position_of_cell", target)
	var clicked: Vector2i = board.call("click_at_screen_position", screen_pos)
	eq(clicked, target, "клик мыши попал в клетку")
	eq(scene.call("get_state")["player_cell"], target, "клик мыши переместил игрока")

	scene.call("move_to_cell", Vector2i(5, 8))
	key_event = InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_E
	board.call("_unhandled_input", key_event)
	var state: Dictionary = scene.call("get_state")
	expect((state["used_objects"] as Array).has("m7_terminal"), "клавиша E взаимодействует с объектом рядом")
	_free_scene(scene)
