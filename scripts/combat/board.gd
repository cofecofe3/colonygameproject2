extends Node2D
## Изометрическая доска (T-007): земля вне Y-sort, стены/объекты и юниты под общим
## Node2D с y_sort_enabled, камера, подсветка клетки и возврат Vector2i по клику.
## Геометрия сетки — в GridRules; здесь только адаптер сцены и ввод.

const GridCore := preload("res://scripts/core/grid_rules.gd")

const SOURCE_ID: int = 0
const GROUND_TILES: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0)]
const OBJECT_TILE := Vector2i(2, 0)
const OBJECT_CELLS := [
	Vector2i(5, 3),
	Vector2i(6, 6),
	Vector2i(8, 4),
	Vector2i(2, 7),
	Vector2i(9, 9),
]
const UNIT_CELLS := [Vector2i(4, 5), Vector2i(5, 4), Vector2i(5, 5)]
const UNIT_COLORS := [
	Color(0.31, 0.70, 0.65),
	Color(0.79, 0.59, 0.31),
	Color(0.72, 0.36, 0.36),
]
## Цвета зон подсветки (данные клеток приходят из CombatPreview/CombatState, T-014).
const HIGHLIGHT_COLORS: Dictionary = {
	"reachable": Color(0.35, 0.75, 0.68, 0.22),
	"path": Color(0.45, 0.88, 0.78, 0.45),
	"los": Color(0.85, 0.82, 0.42, 0.35),
	"los_blocked": Color(0.85, 0.35, 0.35, 0.38),
	"target_half": Color(0.95, 0.68, 0.25, 0.5),
	"target_full": Color(0.9, 0.3, 0.3, 0.5),
	"self_half": Color(0.95, 0.82, 0.35, 0.4),
	"self_full": Color(0.75, 0.35, 0.55, 0.45),
	"blast": Color(0.95, 0.32, 0.2, 0.4),
	"scatter": Color(0.95, 0.65, 0.25, 0.28),
	"target": Color(1.0, 0.82, 0.35, 0.55),
}
const ZONE_POLYGON: Array[Vector2] = [
	Vector2(0, -7), Vector2(14, 0), Vector2(0, 7), Vector2(-14, 0),
]

signal cell_clicked(cell: Vector2i)
signal cell_hovered(cell: Vector2i)

var hovered_cell: Vector2i = GridCore.INVALID_CELL
var selected_cell: Vector2i = GridCore.INVALID_CELL

var _initialized: bool = false
var _ground: TileMapLayer
var _objects: TileMapLayer
var _entities: Node2D
var _highlight: Polygon2D
var _selected_highlight: Polygon2D
var _zone_root: Node2D
var _zone_cells: Dictionary = {}
var _zone_nodes: Dictionary = {}
var _camera: Camera2D
var _unit_markers: Array[Node2D] = []


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_ground = get_node_or_null("Ground") as TileMapLayer
	_entities = get_node_or_null("Entities") as Node2D
	_highlight = get_node_or_null("Highlight") as Polygon2D
	_selected_highlight = get_node_or_null("Selected") as Polygon2D
	_camera = get_node_or_null("Camera2D") as Camera2D
	if _ground == null or _entities == null:
		push_error("Board scene is missing Ground/Entities nodes")
		return
	_objects = _entities.get_node_or_null("Objects") as TileMapLayer
	_ensure_zone_layer()
	_build_layers()
	_spawn_placeholder_units()
	_update_highlights()


## Включить/выключить доску (и её камеру) при показе поверх других экранов.
func set_active(active: bool) -> void:
	_ensure_initialized()
	visible = active
	if _camera != null:
		_camera.enabled = active
		if active and _camera.is_inside_tree():
			_camera.make_current()
	set_process_unhandled_input(active)
	if not active:
		_set_hovered(GridCore.INVALID_CELL)
	_update_highlights()


## Мировые координаты центра клетки.
func cell_center(cell: Vector2i) -> Vector2:
	_ensure_initialized()
	if _ground == null:
		return GridCore.cell_to_local(cell)
	return _ground.to_global(GridCore.cell_to_local(cell))


func cell_at_world_position(world_pos: Vector2) -> Vector2i:
	_ensure_initialized()
	if _ground == null:
		return GridCore.INVALID_CELL
	var local_pos: Vector2 = _ground.to_local(world_pos)
	var cell: Vector2i = GridCore.local_to_cell(local_pos)
	if not GridCore.in_bounds(cell):
		return GridCore.INVALID_CELL
	return cell


func cell_at_screen_position(screen_pos: Vector2) -> Vector2i:
	_ensure_initialized()
	var canvas: Transform2D = _canvas_transform()
	var world_pos: Vector2 = canvas.affine_inverse() * screen_pos
	return cell_at_world_position(world_pos)


func screen_position_of_cell(cell: Vector2i) -> Vector2:
	_ensure_initialized()
	return _canvas_transform() * cell_center(cell)


func hover_at_screen_position(screen_pos: Vector2) -> Vector2i:
	var cell: Vector2i = cell_at_screen_position(screen_pos)
	_set_hovered(cell)
	return cell


## Обработать клик по экранной точке: вернуть клетку (или INVALID_CELL) и сообщить сигналом.
func click_at_screen_position(screen_pos: Vector2) -> Vector2i:
	var cell: Vector2i = cell_at_screen_position(screen_pos)
	if cell == GridCore.INVALID_CELL:
		return cell
	selected_cell = cell
	_update_highlights()
	cell_clicked.emit(cell)
	return cell


func get_unit_markers() -> Array[Node2D]:
	_ensure_initialized()
	return _unit_markers.duplicate()


## Клетки препятствий доски (для CombatState; cover задаёт боевой слой).
func get_obstacle_cells() -> Array[Vector2i]:
	_ensure_initialized()
	var cells: Array[Vector2i] = []
	for cell in OBJECT_CELLS:
		if GridCore.in_bounds(cell):
			cells.append(cell)
	return cells


## Заменить все зоны подсветки: { kind: [Vector2i, ...] }. Некорректные клетки игнорируются.
func set_highlights(zones: Dictionary) -> void:
	_ensure_initialized()
	_zone_cells.clear()
	for kind_value in zones.keys():
		var kind: String = String(kind_value)
		if kind.is_empty():
			continue
		var cells_value: Variant = zones[kind_value]
		if not (cells_value is Array):
			continue
		var cells: Array[Vector2i] = _normalize_cells(cells_value)
		if not cells.is_empty():
			_zone_cells[kind] = cells
	_rebuild_zone_nodes()


## Заменить одну зону подсветки (пустой список убирает зону).
func set_highlight_cells(kind: String, cells: Array) -> void:
	_ensure_initialized()
	if kind.is_empty():
		return
	var normalized: Array[Vector2i] = _normalize_cells(cells)
	if normalized.is_empty():
		_zone_cells.erase(kind)
	else:
		_zone_cells[kind] = normalized
	_rebuild_zone_nodes()


func clear_highlights() -> void:
	_ensure_initialized()
	_zone_cells.clear()
	_rebuild_zone_nodes()


func get_highlight_cells(kind: String) -> Array[Vector2i]:
	_ensure_initialized()
	var cells: Array[Vector2i] = []
	if not _zone_cells.has(kind):
		return cells
	var stored: Variant = _zone_cells[kind]
	if stored is Array:
		for value in stored:
			if value is Vector2i:
				cells.append(value)
	return cells


func get_highlight_kinds() -> Array[String]:
	_ensure_initialized()
	var kinds: Array[String] = []
	for kind in _zone_cells.keys():
		kinds.append(String(kind))
	kinds.sort()
	return kinds


func _ensure_zone_layer() -> void:
	if _zone_root != null and is_instance_valid(_zone_root):
		return
	var existing: Node2D = get_node_or_null("Zones") as Node2D
	if existing != null:
		_zone_root = existing
		return
	_zone_root = Node2D.new()
	_zone_root.name = "Zones"
	add_child(_zone_root)
	if _highlight != null and _highlight.get_parent() == self:
		move_child(_zone_root, _highlight.get_index())


func _normalize_cells(cells_value: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var seen: Dictionary = {}
	for value in cells_value:
		if not (value is Vector2i):
			continue
		var cell: Vector2i = value
		if not GridCore.in_bounds(cell) or seen.has(cell):
			continue
		seen[cell] = true
		result.append(cell)
	return result


func _rebuild_zone_nodes() -> void:
	if _zone_root == null or not is_instance_valid(_zone_root):
		return
	for child in _zone_root.get_children():
		_zone_root.remove_child(child)
		child.free()
	_zone_nodes.clear()
	var kinds: Array[String] = []
	for kind in _zone_cells.keys():
		kinds.append(String(kind))
	kinds.sort()
	for kind in kinds:
		var cells: Array[Vector2i] = []
		var stored: Variant = _zone_cells[kind]
		if stored is Array:
			for value in stored:
				if value is Vector2i:
					cells.append(value)
		if cells.is_empty():
			continue
		var layer := Node2D.new()
		layer.name = "Zone_%s" % kind
		layer.set_meta("kind", kind)
		var color: Color = HIGHLIGHT_COLORS.get(kind, Color(0.8, 0.8, 0.8, 0.35))
		for cell in cells:
			var poly := Polygon2D.new()
			poly.name = "Cell_%d_%d" % [cell.x, cell.y]
			poly.position = to_local(cell_center(cell))
			poly.polygon = PackedVector2Array(ZONE_POLYGON)
			poly.color = color
			poly.set_meta("cell", cell)
			layer.add_child(poly)
		_zone_root.add_child(layer)
		_zone_nodes[kind] = layer


## Заменить плейсхолдер-юниты маркерами из состояния боя (T-008).
## Ожидает элементы { id, team, cell, hp }; мёртвые и некорректные пропускаются.
func set_units(units: Array, active_unit_id: String = "") -> void:
	_ensure_initialized()
	if _entities == null:
		return
	_clear_unit_markers()
	for unit_value in units:
		if not (unit_value is Dictionary):
			continue
		var unit: Dictionary = unit_value
		if int(unit.get("hp", 1)) <= 0:
			continue
		var cell_value: Variant = unit.get("cell", null)
		if not (cell_value is Vector2i) or not GridCore.in_bounds(cell_value):
			continue
		var unit_id: String = String(unit.get("id", ""))
		var team: String = String(unit.get("team", ""))
		var color: Color = UNIT_COLORS[0] if team == "player" else UNIT_COLORS[2]
		var marker_name: String = "Unit_%s" % unit_id if not unit_id.is_empty() else "Unit"
		var marker: Node2D = _create_unit_marker(marker_name, cell_value, color)
		marker.set_meta("id", unit_id)
		marker.set_meta("team", team)
		marker.set_meta("active", unit_id == active_unit_id)
		if unit_id == active_unit_id:
			marker.scale = Vector2(1.18, 1.18)
		_entities.add_child(marker)
		_unit_markers.append(marker)


func _clear_unit_markers() -> void:
	for marker in _unit_markers:
		if is_instance_valid(marker):
			if marker.get_parent() != null:
				marker.get_parent().remove_child(marker)
			marker.free()
	_unit_markers.clear()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or (is_inside_tree() and not is_visible_in_tree()):
		return
	_ensure_initialized()
	if event is InputEventMouseMotion:
		hover_at_screen_position((event as InputEventMouseMotion).position)
	elif event is InputEventMouseButton:
		var button_event: InputEventMouseButton = event as InputEventMouseButton
		if button_event.pressed and button_event.button_index == MOUSE_BUTTON_LEFT:
			click_at_screen_position(button_event.position)


## В дереве сцены — экранная проекция камеры; вне дерева (headless-тесты) — локальные координаты.
func _canvas_transform() -> Transform2D:
	if is_inside_tree():
		var viewport: Viewport = get_viewport()
		if viewport != null:
			return viewport.get_canvas_transform()
	return Transform2D.IDENTITY


func _set_hovered(cell: Vector2i) -> void:
	if cell == hovered_cell:
		return
	hovered_cell = cell
	_update_highlights()
	cell_hovered.emit(cell)


func _update_highlights() -> void:
	if _highlight != null:
		_highlight.visible = GridCore.in_bounds(hovered_cell)
		if _highlight.visible:
			_highlight.position = to_local(cell_center(hovered_cell))
	if _selected_highlight != null:
		_selected_highlight.visible = GridCore.in_bounds(selected_cell)
		if _selected_highlight.visible:
			_selected_highlight.position = to_local(cell_center(selected_cell))


func _build_layers() -> void:
	var tile_set: TileSet = _build_placeholder_tileset()
	_ground.tile_set = tile_set
	for x in range(GridCore.WIDTH):
		for y in range(GridCore.HEIGHT):
			var cell := Vector2i(x, y)
			_ground.set_cell(cell, SOURCE_ID, GROUND_TILES[(x + y) % GROUND_TILES.size()])
	if _objects == null:
		return
	_objects.tile_set = tile_set
	for cell in OBJECT_CELLS:
		if GridCore.in_bounds(cell):
			_objects.set_cell(cell, SOURCE_ID, OBJECT_TILE)


func _build_placeholder_tileset() -> TileSet:
	var image := Image.create(GridCore.TILE_WIDTH * 3, GridCore.TILE_HEIGHT, false, Image.FORMAT_RGBA8)
	_draw_placeholder_tile(image, 0, Color(0.13, 0.19, 0.22), Color(0.20, 0.27, 0.31))
	_draw_placeholder_tile(image, GridCore.TILE_WIDTH, Color(0.16, 0.22, 0.25), Color(0.24, 0.32, 0.36))
	_draw_placeholder_tile(
		image,
		GridCore.TILE_WIDTH * 2,
		Color(0.48, 0.35, 0.22),
		Color(0.66, 0.49, 0.30),
		Color(0.62, 0.45, 0.27)
	)
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	var tile_set := TileSet.new()
	tile_set.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	tile_set.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	tile_set.tile_size = Vector2i(GridCore.TILE_WIDTH, GridCore.TILE_HEIGHT)
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(GridCore.TILE_WIDTH, GridCore.TILE_HEIGHT)
	for tile in [GROUND_TILES[0], GROUND_TILES[1], OBJECT_TILE]:
		source.create_tile(tile)
	tile_set.add_source(source, SOURCE_ID)
	return tile_set


func _draw_placeholder_tile(
	image: Image,
	origin_x: int,
	fill: Color,
	border: Color,
	inner: Color = Color(0, 0, 0, 0)
) -> void:
	for y in range(GridCore.TILE_HEIGHT):
		for x in range(GridCore.TILE_WIDTH):
			var distance: float = (
				absf(float(x) - 15.5) / 16.0 + absf(float(y) - 7.5) / 8.0
			)
			if distance > 1.0:
				continue
			var color: Color = fill
			if distance > 0.84:
				color = border
			elif inner.a > 0.0 and distance < 0.42:
				color = inner
			image.set_pixel(origin_x + x, y, color)


func _spawn_placeholder_units() -> void:
	if _entities == null or not _unit_markers.is_empty():
		return
	for index in range(UNIT_CELLS.size()):
		var cell: Vector2i = UNIT_CELLS[index]
		if not GridCore.in_bounds(cell):
			continue
		var marker: Node2D = _create_unit_marker(
			"UnitMarker_%d" % (index + 1),
			cell,
			UNIT_COLORS[index % UNIT_COLORS.size()]
		)
		marker.set_meta("id", "placeholder_%d" % (index + 1))
		marker.set_meta("team", "player" if index == 0 else "enemy")
		marker.set_meta("active", index == 0)
		_entities.add_child(marker)
		_unit_markers.append(marker)


func _create_unit_marker(marker_name: String, cell: Vector2i, color: Color) -> Node2D:
	var marker := Node2D.new()
	marker.name = marker_name
	marker.position = GridCore.cell_to_local(cell)
	marker.set_meta("cell", cell)
	var shadow := Polygon2D.new()
	shadow.polygon = PackedVector2Array([
		Vector2(-10, 0), Vector2(0, -5), Vector2(10, 0), Vector2(0, 5),
	])
	shadow.color = Color(0, 0, 0, 0.35)
	marker.add_child(shadow)
	var body := Polygon2D.new()
	body.polygon = PackedVector2Array([
		Vector2(-7, 0), Vector2(-6, -11), Vector2(-3, -19),
		Vector2(3, -19), Vector2(6, -11), Vector2(7, 0), Vector2(0, 4),
	])
	body.color = color
	marker.add_child(body)
	return marker
