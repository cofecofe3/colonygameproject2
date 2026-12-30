class_name CombatState
extends RefCounted
## Чистые правила боя T-008: очередь хода, AP, перемещение, победа/поражение.
## Все функции возвращают новое состояние и не мутируют вход; RNG не используется.
## Клетки — Vector2i; препятствия — { cell, cover }.

const GridCore := preload("res://scripts/core/grid_rules.gd")

const MAX_AP: int = 2
const MOVE_COST: int = 1
const MOVE_RANGE: int = 4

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


## Доступные активному юниту клетки за один ход (до 4 шагов, 1 AP), в порядке BFS.
static func reachable_cells(state: Dictionary, unit_id: String) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var bfs: Dictionary = _bfs(state, unit_id)
	var cells_value: Variant = bfs.get("cells", [])
	if cells_value is Array:
		for cell_value in cells_value:
			if cell_value is Vector2i:
				cells.append(cell_value)
	return cells


## Кратчайший ортогональный путь от текущей клетки до target (без старта, с целью).
## Пустой массив, если ход невозможен или цель недостижима за MOVE_RANGE.
static func movement_path(state: Dictionary, unit_id: String, target_cell: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var bfs: Dictionary = _bfs(state, unit_id)
	var cells_value: Variant = bfs.get("cells", [])
	if not (cells_value is Array) or not (cells_value as Array).has(target_cell):
		return path
	var start: Vector2i = GridCore.INVALID_CELL
	var start_value: Variant = bfs.get("start", null)
	if start_value is Vector2i:
		start = start_value
	var parent: Dictionary = {}
	var parent_value: Variant = bfs.get("parent", {})
	if parent_value is Dictionary:
		parent = parent_value
	var current: Vector2i = target_cell
	var guard: int = 0
	while current != start and guard <= GridCore.WIDTH * GridCore.HEIGHT:
		guard += 1
		path.append(current)
		var previous_value: Variant = parent.get(current, null)
		if not (previous_value is Vector2i):
			return []
		current = previous_value
	if current != start:
		return []
	path.reverse()
	return path


static func can_move_to(state: Dictionary, unit_id: String, target_cell: Vector2i) -> bool:
	return not movement_path(state, unit_id, target_cell).is_empty()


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


## BFS по ортогональным соседям (С, В, Ю, З) до MOVE_RANGE; препятствия и юниты блокируют.
static func _bfs(state: Dictionary, unit_id: String) -> Dictionary:
	var result: Dictionary = {
		"cells": [],
		"parent": {},
		"start": GridCore.INVALID_CELL,
	}
	if not _can_move(state, unit_id):
		return result
	var unit: Dictionary = get_unit(state, unit_id)
	var start: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	if not GridCore.in_bounds(start):
		return result
	var visited: Dictionary = {start: true}
	var parent: Dictionary = {}
	var distance: Dictionary = {start: 0}
	var queue: Array[Vector2i] = [start]
	var head: int = 0
	var cells: Array[Vector2i] = []
	while head < queue.size():
		var cell: Vector2i = queue[head]
		head += 1
		var dist: int = int(distance[cell])
		if dist >= MOVE_RANGE:
			continue
		for offset in NEIGHBOR_OFFSETS:
			var next_cell: Vector2i = cell + offset
			if visited.has(next_cell):
				continue
			visited[next_cell] = true
			if is_cell_blocked(state, next_cell, unit_id):
				continue
			parent[next_cell] = cell
			distance[next_cell] = dist + 1
			cells.append(next_cell)
			queue.append(next_cell)
	result["cells"] = cells
	result["parent"] = parent
	result["start"] = start
	return result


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
