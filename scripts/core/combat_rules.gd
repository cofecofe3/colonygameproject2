class_name CombatState
extends RefCounted
## Чистые правила боя T-008–T-009: очередь/AP/движение, LOS, укрытия и пути (AStarGrid2D).
## Все функции возвращают новое состояние и не мутируют вход; RNG не используется.
## Клетки — Vector2i; препятствия — { cell, cover }.

const GridCore := preload("res://scripts/core/grid_rules.gd")

const MAX_AP: int = 2
const MOVE_COST: int = 1
const MOVE_RANGE: int = 4
const HALF_COVER_BONUS: int = 2

const TEAM_PLAYER: String = "player"
const TEAM_ENEMY: String = "enemy"

const STATUS_ONGOING: String = "ongoing"
const STATUS_VICTORY: String = "victory"
const STATUS_DEFEAT: String = "defeat"

const COVER_NONE: String = "none"
const COVER_HALF: String = "half"
const COVER_FULL: String = "full"
const COVERS: Array[String] = [COVER_NONE, COVER_HALF, COVER_FULL]

## Ортогональные соседи: С, В, Ю, З (без диагоналей); порядок обхода детерминирован.
const NEIGHBOR_OFFSETS: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
]


## Начальное состояние боя. Юниты нормализуются, очередь — игрок → враги по id.
## Первый юнит начинает ход с MAX_AP, остальные получают AP в начале своего хода.
static func create_state(units: Array, obstacles: Array = []) -> Dictionary:
	var normalized_units: Array = []
	var seen_ids: Dictionary = {}
	for unit_value in units:
		if not (unit_value is Dictionary):
			continue
		var unit: Dictionary = normalize_unit(unit_value)
		var unit_id: String = String(unit.get("id", ""))
		if unit_id.is_empty() or seen_ids.has(unit_id):
			continue
		if not GridCore.in_bounds(unit.get("cell", GridCore.INVALID_CELL)):
			continue
		seen_ids[unit_id] = true
		unit["ap"] = 0
		normalized_units.append(unit)
	var state: Dictionary = {
		"units": normalized_units,
		"obstacles": normalize_obstacles(obstacles),
		"active_unit_id": "",
		"round": 1,
		"status": STATUS_ONGOING,
		"log": [],
	}
	return refresh_status(state)


## Нормализовать юнита: поля из контракта боя и безопасные значения по умолчанию.
static func normalize_unit(data: Dictionary) -> Dictionary:
	var max_hp: int = maxi(1, int(data.get("max_hp", data.get("hp", 1))))
	var hp: int = clampi(int(data.get("hp", max_hp)), 0, max_hp)
	var attributes: Dictionary = {}
	var attributes_value: Variant = data.get("attributes", {})
	if attributes_value is Dictionary:
		attributes = (attributes_value as Dictionary).duplicate(true)
	var skills: Dictionary = {}
	var skills_value: Variant = data.get("skills", {})
	if skills_value is Dictionary:
		skills = (skills_value as Dictionary).duplicate(true)
	var perks: Array = []
	var perks_value: Variant = data.get("perks", [])
	if perks_value is Array:
		perks = (perks_value as Array).duplicate(true)
	var cell: Vector2i = GridCore.INVALID_CELL
	var cell_value: Variant = data.get("cell", null)
	if cell_value is Vector2i:
		cell = cell_value
	return {
		"id": String(data.get("id", "")),
		"team": String(data.get("team", TEAM_ENEMY)),
		"cell": cell,
		"hp": hp,
		"max_hp": max_hp,
		"ap": clampi(int(data.get("ap", 0)), 0, MAX_AP),
		"attributes": attributes,
		"skills": skills,
		"perks": perks,
		"weapon_id": String(data.get("weapon_id", "")),
		"jammed": bool(data.get("jammed", false)),
		"jammed_until_end": bool(data.get("jammed_until_end", false)),
	}


## Нормализовать препятствие: Vector2i допустим как full-препятствие; некорректное → {}.
static func normalize_obstacle(value: Variant) -> Dictionary:
	if value is Vector2i:
		var cell_only: Vector2i = value
		if not GridCore.in_bounds(cell_only):
			return {}
		return {"cell": cell_only, "cover": COVER_FULL}
	if not (value is Dictionary):
		return {}
	var data: Dictionary = value
	var cell: Vector2i = GridCore.INVALID_CELL
	var cell_value: Variant = data.get("cell", null)
	if cell_value is Vector2i:
		cell = cell_value
	if not GridCore.in_bounds(cell):
		return {}
	var cover: String = String(data.get("cover", COVER_FULL))
	if not COVERS.has(cover):
		cover = COVER_FULL
	return {"cell": cell, "cover": cover}


static func normalize_obstacles(obstacles: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seen: Dictionary = {}
	for value in obstacles:
		var obstacle: Dictionary = normalize_obstacle(value)
		if obstacle.is_empty():
			continue
		var cell: Vector2i = obstacle["cell"]
		if seen.has(cell):
			continue
		seen[cell] = true
		result.append(obstacle)
	return result


## Очередь живых юнитов: игрок первым, затем враги по возрастанию id.
static func turn_order(state: Dictionary) -> Array[String]:
	var entries: Array[Dictionary] = []
	var units_value: Variant = state.get("units", [])
	if units_value is Array:
		for unit_value in units_value:
			if not (unit_value is Dictionary):
				continue
			var unit: Dictionary = unit_value
			var unit_id: String = String(unit.get("id", ""))
			if unit_id.is_empty() or int(unit.get("hp", 0)) <= 0:
				continue
			var priority: int = 0 if String(unit.get("team", "")) == TEAM_PLAYER else 1
			entries.append({"id": unit_id, "priority": priority})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["priority"]) != int(b["priority"]):
			return int(a["priority"]) < int(b["priority"])
		return String(a["id"]) < String(b["id"])
	)
	var ids: Array[String] = []
	for entry in entries:
		ids.append(String(entry["id"]))
	return ids


## Идентификатор активного живого юнита или "" (в терминальном статусе).
static func active_unit_id(state: Dictionary) -> String:
	var active: String = String(state.get("active_unit_id", ""))
	if active.is_empty():
		return ""
	var unit: Dictionary = _find_unit_ref(state, active)
	if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
		return ""
	return active


## Копия активного юнита или {}.
static func active_unit(state: Dictionary) -> Dictionary:
	return get_unit(state, active_unit_id(state))


## Копия юнита по id или {}.
static func get_unit(state: Dictionary, unit_id: String) -> Dictionary:
	var unit: Dictionary = _find_unit_ref(state, unit_id)
	return unit.duplicate(true) if not unit.is_empty() else {}


## Копия живого юнита в клетке или {} (мёртвые клетку не занимают).
static func unit_at(state: Dictionary, cell: Vector2i) -> Dictionary:
	var units_value: Variant = state.get("units", [])
	if not (units_value is Array):
		return {}
	for unit_value in units_value:
		if not (unit_value is Dictionary):
			continue
		var unit: Dictionary = unit_value
		if int(unit.get("hp", 0)) <= 0:
			continue
		if unit.get("cell", GridCore.INVALID_CELL) == cell:
			return unit.duplicate(true)
	return {}


## Копия препятствия в клетке или {}.
static func obstacle_at(state: Dictionary, cell: Vector2i) -> Dictionary:
	var obstacles_value: Variant = state.get("obstacles", [])
	if not (obstacles_value is Array):
		return {}
	for obstacle_value in obstacles_value:
		if not (obstacle_value is Dictionary):
			continue
		var obstacle: Dictionary = obstacle_value
		if obstacle.get("cell", GridCore.INVALID_CELL) == cell:
			return obstacle.duplicate(true)
	return {}


## Клетка непроходима: вне сетки, препятствие или живой юнит (кроме ignore_unit_id).
static func is_cell_blocked(state: Dictionary, cell: Vector2i, ignore_unit_id: String = "") -> bool:
	if not GridCore.in_bounds(cell):
		return true
	if not obstacle_at(state, cell).is_empty():
		return true
	var occupant: Dictionary = unit_at(state, cell)
	if not occupant.is_empty() and String(occupant.get("id", "")) != ignore_unit_id:
		return true
	return false


## Навигационная сетка AStarGrid2D в изометрическом режиме доски (12×12, 32×16,
## CELL_SHAPE_ISOMETRIC_DOWN, без диагоналей). Препятствия и живые юниты —
## непроходимы; ignore_unit_id (сам идущий юнит) не блокирует. Точка клетки
## совпадает с GridRules.cell_to_local.
static func navigation_grid(state: Dictionary, ignore_unit_id: String = "") -> AStarGrid2D:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, GridCore.WIDTH, GridCore.HEIGHT)
	grid.cell_size = Vector2(float(GridCore.TILE_WIDTH), float(GridCore.TILE_HEIGHT))
	grid.cell_shape = AStarGrid2D.CELL_SHAPE_ISOMETRIC_DOWN
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	grid.update()
	var obstacles_value: Variant = state.get("obstacles", [])
	if obstacles_value is Array:
		for obstacle_value in obstacles_value:
			if not (obstacle_value is Dictionary):
				continue
			var obstacle_cell: Variant = (obstacle_value as Dictionary).get("cell", null)
			if obstacle_cell is Vector2i and GridCore.in_bounds(obstacle_cell):
				grid.set_point_solid(obstacle_cell, true)
	var units_value: Variant = state.get("units", [])
	if units_value is Array:
		for unit_value in units_value:
			if not (unit_value is Dictionary):
				continue
			var unit: Dictionary = unit_value
			if int(unit.get("hp", 0)) <= 0:
				continue
			if not ignore_unit_id.is_empty() and String(unit.get("id", "")) == ignore_unit_id:
				continue
			var unit_cell: Variant = unit.get("cell", null)
			if unit_cell is Vector2i and GridCore.in_bounds(unit_cell):
				grid.set_point_solid(unit_cell, true)
	return grid


## Доступные активному юниту клетки за один ход (до 4 шагов, 1 AP).
## Достижимость считает AStarGrid2D; порядок детерминирован обходом С, В, Ю, З.
static func reachable_cells(state: Dictionary, unit_id: String) -> Array[Vector2i]:
	if not _can_move(state, unit_id):
		return []
	var unit: Dictionary = get_unit(state, unit_id)
	var start: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	if not GridCore.in_bounds(start):
		return []
	var grid: AStarGrid2D = navigation_grid(state, unit_id)
	var reachable: Dictionary = {}
	for x in range(GridCore.WIDTH):
		for y in range(GridCore.HEIGHT):
			var cell := Vector2i(x, y)
			if cell == start or grid.is_point_solid(cell):
				continue
			var path: Array[Vector2i] = grid.get_id_path(start, cell)
			if path.size() >= 2 and path.size() - 1 <= MOVE_RANGE:
				reachable[cell] = true
	return _order_cells_bfs(start, reachable)


## Кратчайший ортогональный путь от текущей клетки до target (без старта, с целью).
## Путь считает AStarGrid2D (изометрическая сетка, без диагоналей); пустой массив,
## если ход невозможен или цель недостижима за MOVE_RANGE.
static func movement_path(state: Dictionary, unit_id: String, target_cell: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not _can_move(state, unit_id):
		return path
	if not GridCore.in_bounds(target_cell):
		return path
	var unit: Dictionary = get_unit(state, unit_id)
	var start: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	if not GridCore.in_bounds(start) or start == target_cell:
		return path
	if is_cell_blocked(state, target_cell, unit_id):
		return path
	var grid: AStarGrid2D = navigation_grid(state, unit_id)
	var full_path: Array[Vector2i] = grid.get_id_path(start, target_cell)
	if full_path.size() < 2 or full_path[0] != start or full_path.back() != target_cell:
		return path
	if full_path.size() - 1 > MOVE_RANGE:
		return path
	for index in range(1, full_path.size()):
		path.append(full_path[index])
	return path


static func can_move_to(state: Dictionary, unit_id: String, target_cell: Vector2i) -> bool:
	return not movement_path(state, unit_id, target_cell).is_empty()


## Клетки суперпокрытия от from до to включительно (целочисленный DDA).
## При проходе ровно через угол добавляет обе смежные клетки — сквозь щель у стены нельзя.
static func _line_cells(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if not GridCore.in_bounds(from_cell) or not GridCore.in_bounds(to_cell):
		return cells
	var current: Vector2i = from_cell
	cells.append(current)
	var dx: int = to_cell.x - from_cell.x
	var dy: int = to_cell.y - from_cell.y
	var nx: int = absi(dx)
	var ny: int = absi(dy)
	var sign_x: int = signi(dx)
	var sign_y: int = signi(dy)
	var ix: int = 0
	var iy: int = 0
	while ix < nx or iy < ny:
		var left: int = (2 * ix + 1) * ny
		var right: int = (2 * iy + 1) * nx
		if left < right:
			current.x += sign_x
			ix += 1
			cells.append(current)
		elif left > right:
			current.y += sign_y
			iy += 1
			cells.append(current)
		else:
			var side_x := Vector2i(current.x + sign_x, current.y)
			var side_y := Vector2i(current.x, current.y + sign_y)
			cells.append(side_x)
			cells.append(side_y)
			current = Vector2i(current.x + sign_x, current.y + sign_y)
			ix += 1
			iy += 1
			cells.append(current)
	return cells


## Прямая видимость между клетками: false вне сетки или если клетки линии перекрыты
## full/стеной; half и none не блокируют, юниты не блокируют, from == to — true.
static func has_los(state: Dictionary, from_cell: Vector2i, to_cell: Vector2i) -> bool:
	return bool(_line_analysis(state, from_cell, to_cell).get("los", false))


## Бонус к сложности firearms от укрытия цели: +2, если на линии между атакующим
## и целью есть half-клетка (обход с фланга/тыла линию не пересекает — 0).
## Полное препятствие блокирует LOS и бонуса не даёт; бонус не складывается.
static func cover_bonus(state: Dictionary, attacker_cell: Vector2i, target_cell: Vector2i) -> int:
	return int(_line_analysis(state, attacker_cell, target_cell).get("cover_bonus", 0))


## Перемещение активного юнита в достижимую клетку за 1 AP (до 4 клеток).
## Недопустимый ход возвращает копию состояния без изменений.
static func move_unit(state: Dictionary, unit_id: String, target_cell: Vector2i) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var path: Array[Vector2i] = movement_path(state, unit_id, target_cell)
	if path.is_empty():
		return next
	var unit: Dictionary = _find_unit_ref(next, unit_id)
	if unit.is_empty():
		return next
	var from_cell: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	unit["cell"] = target_cell
	unit["ap"] = maxi(0, int(unit.get("ap", 0)) - MOVE_COST)
	_append_log(next, {
		"type": "move",
		"unit_id": unit_id,
		"from": from_cell,
		"to": target_cell,
	})
	return next


## Конец хода (0 AP): следующий живой юнит в очереди, AP восстанавливается до 2.
## При переходе через конец очереди раунд увеличивается. В терминальном статусе — no-op.
static func end_turn(state: Dictionary) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	if String(next.get("status", "")) != STATUS_ONGOING:
		return next
	var order: Array[String] = turn_order(next)
	if order.is_empty():
		return refresh_status(next)
	var current_id: String = String(next.get("active_unit_id", ""))
	var index: int = order.find(current_id)
	var next_index: int = 0
	if index >= 0:
		next_index = (index + 1) % order.size()
		var current_unit: Dictionary = _find_unit_ref(next, current_id)
		if not current_unit.is_empty():
			current_unit["ap"] = 0
	if index >= 0 and next_index == 0:
		next["round"] = int(next.get("round", 1)) + 1
	var next_id: String = order[next_index]
	next["active_unit_id"] = next_id
	var next_unit: Dictionary = _find_unit_ref(next, next_id)
	if not next_unit.is_empty():
		next_unit["ap"] = MAX_AP
	_append_log(next, {
		"type": "end_turn",
		"from_unit_id": current_id,
		"to_unit_id": next_id,
	})
	return next


## Пересчитать победу/поражение по HP: игрок ≤ 0 — поражение, все враги ≤ 0 — победа.
## При необходимости назначает первого живого юнита активным и даёт ему MAX_AP.
static func refresh_status(state: Dictionary) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var player_alive: bool = false
	var enemy_alive: bool = false
	var units_value: Variant = next.get("units", [])
	if units_value is Array:
		for unit_value in units_value:
			if not (unit_value is Dictionary):
				continue
			var unit: Dictionary = unit_value
			if int(unit.get("hp", 0)) <= 0:
				continue
			if String(unit.get("team", "")) == TEAM_PLAYER:
				player_alive = true
			else:
				enemy_alive = true
	if not player_alive:
		next["status"] = STATUS_DEFEAT
		next["active_unit_id"] = ""
		return next
	if not enemy_alive:
		next["status"] = STATUS_VICTORY
		next["active_unit_id"] = ""
		return next
	next["status"] = STATUS_ONGOING
	var order: Array[String] = turn_order(next)
	var current_id: String = String(next.get("active_unit_id", ""))
	if current_id.is_empty() or not order.has(current_id):
		var new_id: String = order[0] if not order.is_empty() else ""
		next["active_unit_id"] = new_id
		if not new_id.is_empty():
			var unit_ref: Dictionary = _find_unit_ref(next, new_id)
			if not unit_ref.is_empty():
				unit_ref["ap"] = MAX_AP
	return next


## Разбор линии огня: LOS и бонус укрытия. Полное препятствие (full/стена) блокирует
## LOS; half не блокирует, но даёт +2. Клетки-концы не проверяются, юниты LOS не блокируют.
static func _line_analysis(state: Dictionary, from_cell: Vector2i, to_cell: Vector2i) -> Dictionary:
	var result: Dictionary = {"los": false, "cover_bonus": 0}
	if not GridCore.in_bounds(from_cell) or not GridCore.in_bounds(to_cell):
		return result
	if from_cell == to_cell:
		result["los"] = true
		return result
	var cells: Array[Vector2i] = _line_cells(from_cell, to_cell)
	if cells.size() < 2:
		return result
	var blocked: bool = false
	var half_cover: bool = false
	for index in range(1, cells.size() - 1):
		var obstacle: Dictionary = obstacle_at(state, cells[index])
		if obstacle.is_empty():
			continue
		var cover: String = String(obstacle.get("cover", COVER_FULL))
		if cover == COVER_HALF:
			half_cover = true
		elif cover != COVER_NONE:
			blocked = true
			break
	if blocked:
		return result
	result["los"] = true
	if half_cover:
		result["cover_bonus"] = HALF_COVER_BONUS
	return result


## Детерминированный порядок достижимых клеток: обход в ширину С, В, Ю, З
## только по множеству, которое вернул AStarGrid2D.
static func _order_cells_bfs(start: Vector2i, reachable: Dictionary) -> Array[Vector2i]:
	var ordered: Array[Vector2i] = []
	var visited: Dictionary = {start: true}
	var queue: Array[Vector2i] = [start]
	var head: int = 0
	while head < queue.size():
		var cell: Vector2i = queue[head]
		head += 1
		for offset in NEIGHBOR_OFFSETS:
			var next_cell: Vector2i = cell + offset
			if visited.has(next_cell) or not reachable.has(next_cell):
				continue
			visited[next_cell] = true
			ordered.append(next_cell)
			queue.append(next_cell)
	return ordered


static func _can_move(state: Dictionary, unit_id: String) -> bool:
	if String(state.get("status", "")) != STATUS_ONGOING:
		return false
	if unit_id.is_empty() or unit_id != active_unit_id(state):
		return false
	var unit: Dictionary = get_unit(state, unit_id)
	if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
		return false
	return int(unit.get("ap", 0)) >= MOVE_COST


static func _find_unit_ref(state: Dictionary, unit_id: String) -> Dictionary:
	if unit_id.is_empty():
		return {}
	var units_value: Variant = state.get("units", [])
	if not (units_value is Array):
		return {}
	for unit_value in units_value:
		if not (unit_value is Dictionary):
			continue
		var unit: Dictionary = unit_value
		if String(unit.get("id", "")) == unit_id:
			return unit
	return {}


static func _append_log(state: Dictionary, entry: Dictionary) -> void:
	var log_value: Variant = state.get("log", [])
	var entries: Array = []
	if log_value is Array:
		entries = log_value
	else:
		state["log"] = entries
	entries.append(entry)
