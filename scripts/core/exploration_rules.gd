class_name ExplorationRules
extends RefCounted
## Чистые правила исследования (T-015): сетка 12×12, перемещение по ортогоналям,
## интерактивные объекты и переходы между локациями. Без Node/UI/файлов/Game/RNG.

const GridCore := preload("res://scripts/core/grid_rules.gd")

## Ортогональные соседи: С, В, Ю, З (без диагоналей); порядок обхода детерминирован.
const NEIGHBOR_OFFSETS: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
]

## Экранные направления WASD в изометрии (ромб 2:1): вверх-влево, вверх-вправо,
## вниз-вправо, вниз-влево.
const DIRECTION_OFFSETS: Dictionary = {
	"up": Vector2i(-1, 0),
	"right": Vector2i(0, -1),
	"down": Vector2i(1, 0),
	"left": Vector2i(0, 1),
}

const OBJECT_KINDS: Array[String] = ["terminal", "crate", "tracks", "door", "body"]
const ACTION_MESSAGE: String = "message"
const ACTION_DIALOG: String = "dialog"
const ACTION_BATTLE: String = "battle"
const ACTION_LOOT: String = "loot"
const ACTIONS: Array[String] = [ACTION_MESSAGE, ACTION_DIALOG, ACTION_BATTLE, ACTION_LOOT]


## Клетка из [x, y] или Vector2i; вне формата/нецелые — INVALID_CELL.
static func parse_cell(value: Variant) -> Vector2i:
	if value is Vector2i:
		return value
	if value is Array:
		var parts: Array = value
		if parts.size() != 2:
			return GridCore.INVALID_CELL
		if not _is_number(parts[0]) or not _is_number(parts[1]):
			return GridCore.INVALID_CELL
		var fx: float = float(parts[0])
		var fy: float = float(parts[1])
		if not is_finite(fx) or not is_finite(fy):
			return GridCore.INVALID_CELL
		if fx != floor(fx) or fy != floor(fy):
			return GridCore.INVALID_CELL
		return Vector2i(int(fx), int(fy))
	return GridCore.INVALID_CELL


static func cell_to_array(cell: Vector2i) -> Array:
	return [cell.x, cell.y]


## Нормализация сырой карты из JSON: клетки, уникальные id/клетки, только
## допустимые виды объектов и действия; некорректные записи отбрасываются.
static func normalize_map(data: Dictionary) -> Dictionary:
	var map: Dictionary = {
		"id": String(data.get("id", "")),
		"name_key": String(data.get("name_key", "")),
		"spawn": GridCore.INVALID_CELL,
		"obstacles": [],
		"interactables": [],
		"transitions": [],
	}
	var spawn: Vector2i = parse_cell(data.get("spawn", null))
	if GridCore.in_bounds(spawn):
		map["spawn"] = spawn
	var obstacles: Array = []
	var obstacle_seen: Dictionary = {}
	var raw_obstacles: Variant = data.get("obstacles", [])
	if raw_obstacles is Array:
		for value in (raw_obstacles as Array):
			var cell: Vector2i = parse_cell(value)
			if not GridCore.in_bounds(cell) or obstacle_seen.has(cell):
				continue
			obstacle_seen[cell] = true
			obstacles.append(cell)
	map["obstacles"] = obstacles

	var blocking_seen: Dictionary = obstacle_seen.duplicate()
	var interactables: Array = []
	var object_ids: Dictionary = {}
	var object_cells: Dictionary = {}
	var raw_interactables: Variant = data.get("interactables", [])
	if raw_interactables is Array:
		for value in (raw_interactables as Array):
			if not (value is Dictionary):
				continue
			var normalized: Dictionary = _normalize_interactable(value as Dictionary)
			if normalized.is_empty():
				continue
			var object_id: String = String(normalized.get("id", ""))
			var cell: Vector2i = normalized.get("cell", GridCore.INVALID_CELL)
			if object_ids.has(object_id) or object_cells.has(cell) or obstacle_seen.has(cell):
				continue
			if bool(normalized.get("blocking", true)):
				if blocking_seen.has(cell):
					continue
				blocking_seen[cell] = true
			object_ids[object_id] = true
			object_cells[cell] = true
			interactables.append(normalized)
	map["interactables"] = interactables

	var transitions: Array = []
	var transition_ids: Dictionary = {}
	var transition_cells_seen: Dictionary = {}
	var raw_transitions: Variant = data.get("transitions", [])
	if raw_transitions is Array:
		for value in (raw_transitions as Array):
			if not (value is Dictionary):
				continue
			var normalized: Dictionary = _normalize_transition(value as Dictionary)
			if normalized.is_empty():
				continue
			var transition_id: String = String(normalized.get("id", ""))
			var cell: Vector2i = normalized.get("cell", GridCore.INVALID_CELL)
			if transition_ids.has(transition_id) or transition_cells_seen.has(cell):
				continue
			if blocking_seen.has(cell) or object_cells.has(cell):
				continue
			transition_ids[transition_id] = true
			transition_cells_seen[cell] = true
			transitions.append(normalized)
	map["transitions"] = transitions
	return map


## Начальное состояние исследования в локации. spawn_cell имеет приоритет, затем
## spawn карты, затем первая свободная клетка; состояние не зависит от карты.
static func create_state(location_id: String, map_data: Dictionary, spawn_cell: Variant = null) -> Dictionary:
	var map: Dictionary = normalize_map(map_data)
	var state: Dictionary = {
		"location_id": location_id,
		"player_cell": GridCore.INVALID_CELL,
		"used_objects": [],
	}
	var desired: Vector2i = parse_cell(spawn_cell)
	if GridCore.in_bounds(desired) and not is_blocked(map, desired):
		state["player_cell"] = desired
		return state
	var map_spawn: Vector2i = parse_cell(map.get("spawn", null))
	if GridCore.in_bounds(map_spawn) and not is_blocked(map, map_spawn):
		state["player_cell"] = map_spawn
		return state
	state["player_cell"] = _first_free_cell(map)
	return state


## Переход в другую локацию с сохранением использованных объектов.
static func change_location(
	state: Dictionary,
	location_id: String,
	map_data: Dictionary,
	spawn_cell: Variant = null
) -> Dictionary:
	var next_state: Dictionary = create_state(location_id, map_data, spawn_cell)
	var used_value: Variant = state.get("used_objects", [])
	if used_value is Array:
		next_state["used_objects"] = (used_value as Array).duplicate()
	return next_state


## Клетка непроходима: вне сетки, препятствие или блокирующий интерактивный объект.
static func is_blocked(map: Dictionary, cell: Vector2i) -> bool:
	if not GridCore.in_bounds(cell):
		return true
	var obstacles: Variant = map.get("obstacles", [])
	if obstacles is Array:
		for value in (obstacles as Array):
			if parse_cell(value) == cell:
				return true
	var interactables: Variant = map.get("interactables", [])
	if interactables is Array:
		for value in (interactables as Array):
			if not (value is Dictionary):
				continue
			var item: Dictionary = value
			if bool(item.get("blocking", true)) and parse_cell(item.get("cell", null)) == cell:
				return true
	return false


## Достижимые клетки из from_cell (без старта) в детерминированном порядке BFS С, В, Ю, З.
static func reachable_cells(map: Dictionary, from_cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not GridCore.in_bounds(from_cell) or is_blocked(map, from_cell):
		return result
	var blocked: Dictionary = _blocked_set(map)
	var visited: Dictionary = {from_cell: true}
	var queue: Array[Vector2i] = [from_cell]
	var index: int = 0
	while index < queue.size():
		var current: Vector2i = queue[index]
		index += 1
		for offset in NEIGHBOR_OFFSETS:
			var neighbor: Vector2i = current + offset
			if not GridCore.in_bounds(neighbor) or visited.has(neighbor) or blocked.has(neighbor):
				continue
			visited[neighbor] = true
			result.append(neighbor)
			queue.append(neighbor)
	return result


## Кратчайший путь без старта, с целевой клеткой; пустой, если пути нет или from == to.
static func find_path(map: Dictionary, from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not GridCore.in_bounds(from_cell) or not GridCore.in_bounds(to_cell):
		return path
	if from_cell == to_cell or is_blocked(map, from_cell):
		return path
	var blocked: Dictionary = _blocked_set(map)
	if blocked.has(to_cell):
		return path
	var visited: Dictionary = {from_cell: true}
	var parent: Dictionary = {}
	var queue: Array[Vector2i] = [from_cell]
	var index: int = 0
	var found: bool = false
	while index < queue.size() and not found:
		var current: Vector2i = queue[index]
		index += 1
		for offset in NEIGHBOR_OFFSETS:
			var neighbor: Vector2i = current + offset
			if not GridCore.in_bounds(neighbor) or visited.has(neighbor) or blocked.has(neighbor):
				continue
			visited[neighbor] = true
			parent[neighbor] = current
			if neighbor == to_cell:
				found = true
				break
			queue.append(neighbor)
	if not found:
		return path
	var step_cell: Vector2i = to_cell
	while step_cell != from_cell:
		path.append(step_cell)
		step_cell = parent[step_cell]
	path.reverse()
	return path


static func can_move_to(map: Dictionary, from_cell: Vector2i, to_cell: Vector2i) -> bool:
	if from_cell == to_cell:
		return false
	return not find_path(map, from_cell, to_cell).is_empty()


## Перемещение игрока в любую достижимую клетку (клик по карте). Возвращает копию.
static func move_to(state: Dictionary, map: Dictionary, target_cell: Vector2i) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	if not (next.get("player_cell") is Vector2i):
		return next
	var from_cell: Vector2i = next["player_cell"]
	if from_cell == target_cell or not can_move_to(map, from_cell, target_cell):
		return next
	next["player_cell"] = target_cell
	return next


static func direction_offset(direction: String) -> Vector2i:
	var offset: Variant = DIRECTION_OFFSETS.get(direction, Vector2i.ZERO)
	return offset if offset is Vector2i else Vector2i.ZERO


## Шаг на одну клетку по направлению WASD (up/right/down/left); стены и объекты блокируют.
static func step(state: Dictionary, map: Dictionary, direction: String) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	if not (next.get("player_cell") is Vector2i):
		return next
	var offset: Vector2i = direction_offset(direction)
	if offset == Vector2i.ZERO:
		return next
	var from_cell: Vector2i = next["player_cell"]
	var target: Vector2i = from_cell + offset
	if not GridCore.in_bounds(target) or is_blocked(map, target):
		return next
	next["player_cell"] = target
	return next


static func interactable_at(map: Dictionary, cell: Vector2i) -> Dictionary:
	var items: Variant = map.get("interactables", [])
	if not (items is Array):
		return {}
	for value in (items as Array):
		if not (value is Dictionary):
			continue
		var item: Dictionary = value
		if parse_cell(item.get("cell", null)) == cell:
			return item.duplicate(true)
	return {}


## Клетки ещё не использованных объектов (для подсветки), в порядке данных карты.
static func interactable_cells(map: Dictionary, used_objects: Variant = []) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var used: Dictionary = _used_set(used_objects)
	var items: Variant = map.get("interactables", [])
	if not (items is Array):
		return result
	for value in (items as Array):
		if not (value is Dictionary):
			continue
		var item: Dictionary = value
		if used.has(String(item.get("id", ""))):
			continue
		var cell: Vector2i = parse_cell(item.get("cell", null))
		if GridCore.in_bounds(cell):
			result.append(cell)
	return result


## Ближайший доступный объект: клетка игрока, затем соседи С, В, Ю, З.
static func available_interactable(state: Dictionary, map: Dictionary) -> Dictionary:
	if not (state.get("player_cell") is Vector2i):
		return {}
	var player_cell: Vector2i = state["player_cell"]
	var used: Dictionary = _used_set(state.get("used_objects", []))
	var candidates: Array[Vector2i] = [player_cell]
	for offset in NEIGHBOR_OFFSETS:
		candidates.append(player_cell + offset)
	for cell in candidates:
		var item: Dictionary = interactable_at(map, cell)
		if item.is_empty():
			continue
		if used.has(String(item.get("id", ""))):
			continue
		return item
	return {}


## Взаимодействие с ближайшим объектом. Возвращает { state, outcome };
## outcome пуст, если объекта рядом нет. Объект помечается использованным.
static func interact(state: Dictionary, map: Dictionary) -> Dictionary:
	var result: Dictionary = {
		"state": state.duplicate(true),
		"outcome": {},
	}
	var item: Dictionary = available_interactable(state, map)
	if item.is_empty():
		return result
	var object_id: String = String(item.get("id", ""))
	var next_state: Dictionary = state.duplicate(true)
	var used_value: Variant = next_state.get("used_objects", [])
	var used_array: Array = []
	if used_value is Array:
		used_array = (used_value as Array).duplicate()
	if not used_array.has(object_id):
		used_array.append(object_id)
	next_state["used_objects"] = used_array
	result["state"] = next_state
	var action: String = String(item.get("action", ""))
	var outcome: Dictionary = {
		"type": action,
		"object_id": object_id,
		"kind": String(item.get("kind", "")),
		"cell": item.get("cell", GridCore.INVALID_CELL),
		"label_key": String(item.get("label_key", "")),
	}
	match action:
		ACTION_MESSAGE:
			outcome["text_key"] = String(item.get("text_key", ""))
		ACTION_DIALOG:
			outcome["scene_id"] = String(item.get("scene_id", ""))
		ACTION_BATTLE:
			outcome["battle_id"] = String(item.get("battle_id", ""))
		ACTION_LOOT:
			outcome["item_id"] = String(item.get("item_id", ""))
			outcome["count"] = int(item.get("count", 1))
	if action != ACTION_MESSAGE and item.has("text_key"):
		var optional_text: String = String(item.get("text_key", ""))
		if not optional_text.is_empty():
			outcome["text_key"] = optional_text
	result["outcome"] = outcome
	return result


static func transition_at(map: Dictionary, cell: Vector2i) -> Dictionary:
	var transitions: Variant = map.get("transitions", [])
	if not (transitions is Array):
		return {}
	for value in (transitions as Array):
		if not (value is Dictionary):
			continue
		var item: Dictionary = value
		if parse_cell(item.get("cell", null)) == cell:
			return item.duplicate(true)
	return {}


static func transition_cells(map: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var transitions: Variant = map.get("transitions", [])
	if not (transitions is Array):
		return result
	for value in (transitions as Array):
		if not (value is Dictionary):
			continue
		var cell: Vector2i = parse_cell((value as Dictionary).get("cell", null))
		if GridCore.in_bounds(cell):
			result.append(cell)
	return result


static func _normalize_interactable(raw: Dictionary) -> Dictionary:
	var object_id: String = String(raw.get("id", ""))
	var kind: String = String(raw.get("kind", ""))
	var action: String = String(raw.get("action", ""))
	var cell: Vector2i = parse_cell(raw.get("cell", null))
	if object_id.is_empty() or not OBJECT_KINDS.has(kind) or not GridCore.in_bounds(cell):
		return {}
	if not ACTIONS.has(action):
		return {}
	var result: Dictionary = {
		"id": object_id,
		"kind": kind,
		"cell": cell,
		"blocking": bool(raw.get("blocking", true)),
		"label_key": String(raw.get("label_key", "")),
		"action": action,
	}
	match action:
		ACTION_MESSAGE:
			var text_key: String = String(raw.get("text_key", ""))
			if text_key.is_empty():
				return {}
			result["text_key"] = text_key
		ACTION_DIALOG:
			var scene_id: String = String(raw.get("scene_id", ""))
			if scene_id.is_empty():
				return {}
			result["scene_id"] = scene_id
			_add_optional_text_key(result, raw)
		ACTION_BATTLE:
			var battle_id: String = String(raw.get("battle_id", ""))
			if battle_id.is_empty():
				return {}
			result["battle_id"] = battle_id
			_add_optional_text_key(result, raw)
		ACTION_LOOT:
			var item_id: String = String(raw.get("item_id", ""))
			if item_id.is_empty():
				return {}
			result["item_id"] = item_id
			var count: int = int(raw.get("count", 1))
			if count < 1:
				count = 1
			result["count"] = count
			_add_optional_text_key(result, raw)
	return result


static func _normalize_transition(raw: Dictionary) -> Dictionary:
	var transition_id: String = String(raw.get("id", ""))
	var cell: Vector2i = parse_cell(raw.get("cell", null))
	var to: String = String(raw.get("to", ""))
	var spawn: Vector2i = parse_cell(raw.get("spawn", null))
	var label_key: String = String(raw.get("label_key", ""))
	if transition_id.is_empty() or to.is_empty() or label_key.is_empty():
		return {}
	if not GridCore.in_bounds(cell) or not GridCore.in_bounds(spawn):
		return {}
	return {
		"id": transition_id,
		"cell": cell,
		"to": to,
		"spawn": spawn,
		"label_key": label_key,
	}


static func _add_optional_text_key(result: Dictionary, raw: Dictionary) -> void:
	var text_key: String = String(raw.get("text_key", ""))
	if not text_key.is_empty():
		result["text_key"] = text_key


static func _blocked_set(map: Dictionary) -> Dictionary:
	var blocked: Dictionary = {}
	var obstacles: Variant = map.get("obstacles", [])
	if obstacles is Array:
		for value in (obstacles as Array):
			var cell: Vector2i = parse_cell(value)
			if GridCore.in_bounds(cell):
				blocked[cell] = true
	var interactables: Variant = map.get("interactables", [])
	if interactables is Array:
		for value in (interactables as Array):
			if not (value is Dictionary):
				continue
			var item: Dictionary = value
			if not bool(item.get("blocking", true)):
				continue
			var cell: Vector2i = parse_cell(item.get("cell", null))
			if GridCore.in_bounds(cell):
				blocked[cell] = true
	return blocked


static func _used_set(used_objects: Variant) -> Dictionary:
	var result: Dictionary = {}
	if used_objects is Array:
		for value in (used_objects as Array):
			result[String(value)] = true
	return result


static func _first_free_cell(map: Dictionary) -> Vector2i:
	for y in range(GridCore.HEIGHT):
		for x in range(GridCore.WIDTH):
			var cell := Vector2i(x, y)
			if not is_blocked(map, cell):
				return cell
	return GridCore.INVALID_CELL


static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
