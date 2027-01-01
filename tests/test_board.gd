extends "res://tests/test_case.gd"

const GridCore := preload("res://scripts/core/grid_rules.gd")
const BOARD_SCENE := preload("res://scenes/combat/board.tscn")


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func _spawn_board() -> Node2D:
	var board: Node2D = BOARD_SCENE.instantiate()
	_root().add_child(board)
	return board


func test_board_scene_has_isometric_layers_and_ysort_structure() -> void:
	var board: Node2D = _spawn_board()
	board.call("cell_center", Vector2i.ZERO)
	var ground: TileMapLayer = board.get_node("Ground") as TileMapLayer
	var entities: Node2D = board.get_node("Entities") as Node2D
	var objects: TileMapLayer = entities.get_node("Objects") as TileMapLayer
	expect(ground != null, "Ground — TileMapLayer")
	expect(entities != null, "Entities — Node2D")
	expect(objects != null, "Objects — TileMapLayer")
	expect(ground.tile_set != null, "у земли есть TileSet")
	eq(ground.tile_set.tile_shape, TileSet.TILE_SHAPE_ISOMETRIC, "изометрическая форма тайла")
	eq(ground.tile_set.tile_layout, TileSet.TILE_LAYOUT_DIAMOND_DOWN, "раскладка diamond down")
	eq(ground.tile_set.tile_size, Vector2i(32, 16), "размер тайла 32×16")
	eq(ground.get_used_rect(), Rect2i(0, 0, 12, 12), "земля заполняет 12×12")
	for x in [0, 5, 11]:
		for y in [0, 5, 11]:
			var cell := Vector2i(x, y)
			expect(ground.get_cell_source_id(cell) != -1, "клетка земли %s заполнена" % str(cell))
	eq(ground.y_sort_enabled, false, "земля не в Y-sort")
	eq(entities.y_sort_enabled, true, "Entities включает Y-sort")
	expect(not entities.is_ancestor_of(ground), "земля вне Y-sort Node2D")
	eq(objects.get_parent(), entities, "слой объектов внутри Y-sort")
	eq(objects.y_sort_enabled, true, "слой объектов участвует в Y-sort")
	expect(objects.get_used_cells().size() > 0, "на слое объектов есть плейсхолдеры стен/объектов")
	for cell in objects.get_used_cells():
		eq(GridCore.in_bounds(cell), true, "объект в границах: %s" % str(cell))
		eq(ground.get_cell_source_id(cell) != -1, true, "объект стоит на земле: %s" % str(cell))
	for x in range(GridCore.WIDTH):
		for y in range(GridCore.HEIGHT):
			var cell := Vector2i(x, y)
			eq(ground.to_global(ground.map_to_local(cell)), board.call("cell_center", cell), "центр клетки %s совпадает с TileMapLayer" % str(cell))
	free_board(board)


func test_board_units_share_ysort_parent_and_camera_is_configured() -> void:
	var board: Node2D = _spawn_board()
	var entities: Node2D = board.get_node("Entities") as Node2D
	var objects: TileMapLayer = entities.get_node("Objects") as TileMapLayer
	var markers: Array = board.call("get_unit_markers")
	expect(markers.size() >= 2, "на доске есть плейсхолдеры юнитов")
	for marker_value in markers:
		var marker: Node2D = marker_value as Node2D
		eq(marker.get_parent(), entities, "юнит под общим Y-sort Node2D")
		expect(marker != objects, "юнит не является слоем объектов")
		var cell: Vector2i = marker.get_meta("cell")
		eq(GridCore.in_bounds(cell), true, "клетка юнита в границах")
		eq(marker.global_position, board.call("cell_center", cell), "юнит стоит в центре клетки %s" % str(cell))
	var camera: Camera2D = board.get_node("Camera2D") as Camera2D
	expect(camera != null, "камера есть")
	expect(camera.enabled, "камера включена")
	eq(camera.position, Vector2(16, 96), "камера центрирует доску")
	expect(camera.zoom.x > 1.0, "камера приближает доску")
	board.call("set_active", false)
	expect(not board.visible, "set_active(false) скрывает доску")
	expect(not camera.enabled, "set_active(false) выключает камеру")
	free_board(board)


func test_board_click_and_hover_return_cells_and_update_highlight() -> void:
	var board: Node2D = _spawn_board()
	var clicked: Array = []
	var hovered: Array = []
	board.connect(&"cell_clicked", func(cell: Vector2i) -> void: clicked.append(cell))
	board.connect(&"cell_hovered", func(cell: Vector2i) -> void: hovered.append(cell))

	var highlight: Polygon2D = board.get_node("Highlight") as Polygon2D
	var selected: Polygon2D = board.get_node("Selected") as Polygon2D
	expect(not highlight.visible, "подсветка скрыта до наведения")
	expect(not selected.visible, "выделение скрыто до клика")

	for cell in [Vector2i(0, 0), Vector2i(3, 7), Vector2i(11, 11)]:
		var world_center: Vector2 = board.call("cell_center", cell)
		eq(board.call("cell_at_world_position", world_center), cell, "мировая точка -> %s" % str(cell))
		var screen_pos: Vector2 = board.call("screen_position_of_cell", cell)
		eq(board.call("cell_at_screen_position", screen_pos), cell, "экранная точка -> %s" % str(cell))
		eq(board.call("hover_at_screen_position", screen_pos), cell, "наведение -> %s" % str(cell))
		eq(highlight.visible, true, "подсветка видна")
		eq(highlight.position, board.to_local(world_center), "подсветка на клетке %s" % str(cell))

	clicked.clear()
	var target := Vector2i(4, 5)
	var target_screen: Vector2 = board.call("screen_position_of_cell", target)
	var result: Vector2i = board.call("click_at_screen_position", target_screen)
	eq(result, target, "клик возвращает Vector2i клетки")
	eq(clicked.size(), 1, "сигнал cell_clicked один")
	eq(clicked[0], target, "сигнал с клеткой")
	eq(board.get("selected_cell"), target, "selected_cell обновлён")
	eq(selected.visible, true, "выделение видно")
	eq(selected.position, board.to_local(board.call("cell_center", target)), "выделение на клетке")

	var motion := InputEventMouseMotion.new()
	motion.position = board.call("screen_position_of_cell", Vector2i(2, 3))
	board.call("_unhandled_input", motion)
	eq(board.get("hovered_cell"), Vector2i(2, 3), "движение мыши обновляет hovered_cell")
	eq(hovered.back(), Vector2i(2, 3), "сигнал cell_hovered")

	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	button.position = board.call("screen_position_of_cell", Vector2i(6, 6))
	board.call("_unhandled_input", button)
	eq(clicked.size(), 2, "клик мышью отправляет сигнал")
	eq(clicked[1], Vector2i(6, 6), "клик мышью возвращает клетку")

	var outside_world: Vector2 = board.to_global(Vector2(-1000, -1000))
	var outside_cell: Vector2i = board.call("cell_at_world_position", outside_world)
	eq(outside_cell, GridCore.INVALID_CELL, "точка вне доски -> INVALID_CELL")
	var outside_screen: Vector2 = outside_world
	if board.is_inside_tree() and board.get_viewport() != null:
		outside_screen = board.get_viewport().get_canvas_transform() * outside_world
	eq(board.call("click_at_screen_position", outside_screen), GridCore.INVALID_CELL, "клик вне доски не возвращает клетку")
	eq(clicked.size(), 2, "клик вне доски не шлёт сигнал")
	free_board(board)


func test_board_obstacle_cells_and_set_units_replace_placeholders() -> void:
	var board: Node2D = _spawn_board()
	var entities: Node2D = board.get_node("Entities") as Node2D
	var objects: TileMapLayer = entities.get_node("Objects") as TileMapLayer
	var obstacle_cells: Array = board.call("get_obstacle_cells")
	eq(obstacle_cells.size(), objects.get_used_cells().size(), "клетки препятствий совпадают со слоем Objects")
	for cell in obstacle_cells:
		expect(objects.get_cell_source_id(cell) != -1, "препятствие есть на слое объектов: %s" % str(cell))

	board.call("set_units", [
		{"id": "player", "team": "player", "cell": Vector2i(4, 5), "hp": 14},
		{"id": "enemy_1", "team": "enemy", "cell": Vector2i(7, 5), "hp": 6},
		{"id": "enemy_dead", "team": "enemy", "cell": Vector2i(8, 8), "hp": 0},
		{"id": "enemy_bad", "team": "enemy", "cell": GridCore.INVALID_CELL, "hp": 6},
	], "player")
	var markers: Array = board.call("get_unit_markers")
	eq(markers.size(), 2, "плейсхолдеры заменены живыми юнитами в границах")
	for marker_value in markers:
		var marker: Node2D = marker_value as Node2D
		eq(marker.get_parent(), entities, "маркер юнита под Y-sort Entities")
		var cell: Vector2i = marker.get_meta("cell", GridCore.INVALID_CELL)
		eq(marker.position, board.call("cell_center", cell), "маркер стоит в центре клетки %s" % str(cell))
		expect(marker.name.begins_with("Unit_"), "маркер назван по юниту")
	var player_marker: Node2D = null
	var enemy_marker: Node2D = null
	for marker_value in markers:
		var marker: Node2D = marker_value as Node2D
		if String(marker.get_meta("id", "")) == "player":
			player_marker = marker
		elif String(marker.get_meta("id", "")) == "enemy_1":
			enemy_marker = marker
	expect(player_marker != null and bool(player_marker.get_meta("active", false)), "активный юнит помечен")
	expect(enemy_marker != null and not bool(enemy_marker.get_meta("active", true)), "неактивный юнит не помечен")
	board.call("set_units", [
		{"id": "player", "team": "player", "cell": Vector2i(6, 5), "hp": 14},
	], "player")
	markers = board.call("get_unit_markers")
	eq(markers.size(), 1, "повторный set_units заменяет маркеры, а не добавляет")
	eq((markers[0] as Node2D).get_meta("cell", GridCore.INVALID_CELL), Vector2i(6, 5), "маркер обновлённой клетки")
	free_board(board)


func test_board_zone_highlights_set_get_clear_and_build_nodes() -> void:
	var board: Node2D = _spawn_board()
	board.call("cell_center", Vector2i.ZERO)
	var highlight: Polygon2D = board.get_node("Highlight") as Polygon2D
	var selected: Polygon2D = board.get_node("Selected") as Polygon2D
	expect(highlight != null and selected != null, "одиночные подсветки доски сохранены")

	board.call("set_highlights", {
		"reachable": [Vector2i(1, 1), Vector2i(2, 2), Vector2i(1, 1), Vector2i(99, 99), "bad"],
		"los": [Vector2i(3, 3)],
		"target_half": [Vector2i(4, 4)],
		"empty": [],
	})
	eq(board.call("get_highlight_kinds"), ["los", "reachable", "target_half"] as Array[String], "зоны сохраняются без пустых и сортируются")
	eq(board.call("get_highlight_cells", "reachable"), [Vector2i(1, 1), Vector2i(2, 2)] as Array[Vector2i], "клетки зоны нормализованы и дедуплицированы")
	eq(board.call("get_highlight_cells", "los"), [Vector2i(3, 3)] as Array[Vector2i], "клетки зоны los")
	eq(board.call("get_highlight_cells", "unknown"), [] as Array[Vector2i], "неизвестная зона пуста")
	var zones: Node2D = board.get_node_or_null("Zones") as Node2D
	expect(zones != null, "слой Zones создан в доске")
	if zones != null:
		eq(zones.get_child_count(), 3, "по узлу на зону")
		var reachable_layer: Node2D = zones.get_node_or_null("Zone_reachable") as Node2D
		expect(reachable_layer != null, "узел зоны Zone_reachable")
		if reachable_layer != null:
			eq(reachable_layer.get_child_count(), 2, "полигоны клеток зоны reachable")
			var poly: Polygon2D = reachable_layer.get_node_or_null("Cell_2_2") as Polygon2D
			expect(poly != null, "полигон клетки 2,2")
			if poly != null:
				eq(poly.position, board.to_local(board.call("cell_center", Vector2i(2, 2))), "полигон в центре клетки")
				eq(poly.get_meta("cell", GridCore.INVALID_CELL), Vector2i(2, 2), "meta cell у полигона")
				expect(poly.polygon.size() >= 4, "у полигона есть вершины")
				expect(poly.color.a > 0.0, "цвет полигона задан")

	board.call("set_highlight_cells", "reachable", [Vector2i(5, 5), Vector2i(6, 6)])
	eq(board.call("get_highlight_cells", "reachable"), [Vector2i(5, 5), Vector2i(6, 6)] as Array[Vector2i], "замена одной зоны")
	eq(board.call("get_highlight_cells", "los"), [Vector2i(3, 3)] as Array[Vector2i], "остальные зоны не тронуты")
	if zones != null:
		var replaced: Node2D = zones.get_node_or_null("Zone_reachable") as Node2D
		expect(replaced != null and replaced.get_child_count() == 2, "узлы зоны перестроены")

	board.call("set_highlight_cells", "los", [])
	eq(board.call("get_highlight_kinds"), ["reachable", "target_half"] as Array[String], "пустой список убирает зону")
	board.call("clear_highlights")
	eq(board.call("get_highlight_kinds"), [] as Array[String], "clear_highlights очищает зоны")
	if zones != null:
		eq(zones.get_child_count(), 0, "узлы зон удалены")
	eq(selected.visible, false, "выделение доски не задето зонами")
	expect(highlight != null, "подсветка наведения на месте после очистки зон")
	free_board(board)


func free_board(board: Node2D) -> void:
	if is_instance_valid(board):
		board.free()
