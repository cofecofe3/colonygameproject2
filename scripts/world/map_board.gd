extends Node2D
## Изометрическая карта исследования (T-015): земля вне Y-sort, препятствия,
## объекты-пропсы, выходы и игрок под общим Y-sort Node2D. Точка персонажа — у ног.
## Геометрия — в GridRules; здесь только адаптер карты и ввод.

const GridCore := preload("res://scripts/core/grid_rules.gd")
const Art := preload("res://scripts/world/map_board_art.gd")

const ZONE_POLYGON: Array[Vector2] = [
	Vector2(0, -7), Vector2(14, 0), Vector2(0, 7), Vector2(-14, 0),
]
const HIGHLIGHT_COLORS: Dictionary = {
	"interactable": Color(0.95, 0.82, 0.35, 0.30),
	"usable": Color(0.95, 0.58, 0.22, 0.55),
	"transition": Color(0.35, 0.75, 0.85, 0.35),
}

signal cell_clicked(cell: Vector2i)
signal cell_hovered(cell: Vector2i)
signal move_requested(direction: String)
signal interact_requested

var hovered_cell: Vector2i = GridCore.INVALID_CELL

var _initialized: bool = false
var _ground: TileMapLayer
var _objects: TileMapLayer
var _entities: Node2D
var _highlight: Polygon2D
var _zone_root: Node2D
var _zone_cells: Dictionary = {}
var _zone_nodes: Dictionary = {}
var _camera: Camera2D
var _map: Dictionary = {}
var _player: Node2D
var _props: Array[Node2D] = []
var _exits: Array[Node2D] = []


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_ground = get_node_or_null("Ground") as TileMapLayer
	_entities = get_node_or_null("Entities") as Node2D
	_highlight = get_node_or_null("Highlight") as Polygon2D
	_camera = get_node_or_null("Camera2D") as Camera2D
	if _ground == null or _entities == null:
		push_error("MapBoard scene is missing Ground/Entities nodes")
		return
	_objects = _entities.get_node_or_null("Objects") as TileMapLayer
	_ensure_zone_layer()
	_build_base_layers()
	_update_highlights()


## Применить нормализованную карту и состояние исследования: перестроить препятствия,
## объекты, выходы и маркер игрока.
func apply_map(map: Dictionary, state: Dictionary) -> void:
	_ensure_initialized()
	_map = map.duplicate(true)
	if _objects != null:
		_objects.clear()
		var obstacles: Variant = _map.get("obstacles", [])
		if obstacles is Array:
			for value in (obstacles as Array):
				if value is Vector2i and GridCore.in_bounds(value):
					_objects.set_cell(value, Art.SOURCE_ID, Art.OBSTACLE_TILE)
	_clear_nodes(_props)
	_clear_nodes(_exits)
	_clear_player()
	if _entities != null:
		var interactables: Variant = _map.get("interactables", [])
		if interactables is Array:
			for value in (interactables as Array):
				if not (value is Dictionary):
					continue
				var prop: Node2D = Art.create_prop(value as Dictionary)
				_entities.add_child(prop)
				_props.append(prop)
		var transitions: Variant = _map.get("transitions", [])
		if transitions is Array:
			for value in (transitions as Array):
				if not (value is Dictionary):
					continue
				var exit_marker: Node2D = Art.create_exit_marker(value as Dictionary)
				_entities.add_child(exit_marker)
				_exits.append(exit_marker)
		_player = Art.create_player_marker()
		_entities.add_child(_player)
	var start_cell: Variant = state.get("player_cell", GridCore.INVALID_CELL)
	if start_cell is Vector2i:
		set_player_cell(start_cell)
	_update_highlights()


func set_player_cell(cell: Vector2i) -> void:
	_ensure_initialized()
	if _player == null or not is_instance_valid(_player):
		return
	if not GridCore.in_bounds(cell):
		_player.visible = false
		return
	_player.visible = true
	_player.position = GridCore.cell_to_local(cell)
	_player.set_meta("cell", cell)


func get_player_cell() -> Vector2i:
	_ensure_initialized()
	if _player == null or not is_instance_valid(_player):
		return GridCore.INVALID_CELL
	var value: Variant = _player.get_meta("cell", GridCore.INVALID_CELL)
	return value if value is Vector2i else GridCore.INVALID_CELL


func get_player_marker() -> Node2D:
	_ensure_initialized()
	return _player


func get_object_nodes() -> Array[Node2D]:
	_ensure_initialized()
	return _props.duplicate()


func get_exit_nodes() -> Array[Node2D]:
	_ensure_initialized()
	return _exits.duplicate()


func get_map() -> Dictionary:
	_ensure_initialized()
	return _map.duplicate(true)


func get_obstacle_cells() -> Array[Vector2i]:
	_ensure_initialized()
	var cells: Array[Vector2i] = []
	if _objects != null:
		for cell in _objects.get_used_cells():
			if GridCore.in_bounds(cell):
				cells.append(cell)
	return cells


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
	cell_clicked.emit(cell)
	return cell


## Включить/выключить карту и её камеру.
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
	elif event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if not key_event.pressed or key_event.echo:
			return
		var direction: String = _key_direction(key_event)
		if not direction.is_empty():
			move_requested.emit(direction)
			if is_inside_tree():
				get_viewport().set_input_as_handled()
			return
		if _is_interact_key(key_event):
			interact_requested.emit()
			if is_inside_tree():
				get_viewport().set_input_as_handled()


func _key_direction(event: InputEventKey) -> String:
	var key: int = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	match key:
		KEY_W, KEY_UP:
			return "up"
		KEY_D, KEY_RIGHT:
			return "right"
		KEY_S, KEY_DOWN:
			return "down"
		KEY_A, KEY_LEFT:
			return "left"
	return ""


func _is_interact_key(event: InputEventKey) -> bool:
	var keys: Array[int] = [KEY_E, KEY_ENTER, KEY_KP_ENTER]
	return keys.has(event.keycode) or keys.has(event.physical_keycode)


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


func _clear_nodes(nodes: Array[Node2D]) -> void:
	for node in nodes:
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.free()
	nodes.clear()


func _clear_player() -> void:
	if _player != null and is_instance_valid(_player):
		if _player.get_parent() != null:
			_player.get_parent().remove_child(_player)
		_player.free()
	_player = null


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


func _build_base_layers() -> void:
	var tile_set: TileSet = Art.build_placeholder_tileset()
	_ground.tile_set = tile_set
	for x in range(GridCore.WIDTH):
		for y in range(GridCore.HEIGHT):
			var cell := Vector2i(x, y)
			_ground.set_cell(cell, Art.SOURCE_ID, Art.GROUND_TILES[(x + y) % Art.GROUND_TILES.size()])
	if _objects != null:
		_objects.tile_set = tile_set
