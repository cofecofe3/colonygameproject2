class_name CombatState
extends RefCounted
## Чистые правила боя T-008–T-012: очередь/AP/движение, LOS, укрытия, пути (AStarGrid2D),
## атаки, прицельный выстрел, ближний бой, клин и его починка, контакт (is_engaged),
## толчок, автоатака при разрыве контакта и гранаты.
## Все функции возвращают новое состояние и не мутируют вход; проверки идут через
## переданный check_fn (в игре — Game.check), разброс гранаты — через переданный
## параметром RandomNumberGenerator (в игре — Game.rng); глобальный RNG не используется.
## Клетки — Vector2i; препятствия — { cell, cover }.

const GridCore := preload("res://scripts/core/grid_rules.gd")
const SkillCheckCore := preload("res://scripts/core/skill_check.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")

const MAX_AP: int = 2
const MOVE_COST: int = 1
const MOVE_RANGE: int = 4
const HALF_COVER_BONUS: int = 2
const BASE_ATTACK_DIFFICULTY: int = 10
const AIMED_MODIFIER: int = -2
const AIMED_DAMAGE_BONUS: int = 2
const CRIT_DAMAGE_MULTIPLIER: int = 2
const SHOT_AP_COST: int = 1
const AIMED_AP_COST: int = 2
const MELEE_AP_COST: int = 1
const MELEE_RANGE: int = 1
const JAM_REPAIR_AP_COST: int = 1
const JAM_REPAIR_DIFFICULTY: int = 12
const JAM_REPAIR_AP_REFUND: int = 1
const PUSH_AP_COST: int = 1
const PUSH_DISTANCE: int = 1
const PUSH_BASE_DIFFICULTY: int = 10
const DODGE_BASE_DIFFICULTY: int = 10
const AUTO_ATTACK_DAMAGE_DIVISOR: int = 2
const GRENADE_AP_COST: int = 2
const GRENADE_RANGE: int = 4
const GRENADE_RADIUS: int = 1
const GRENADE_DIFFICULTY: int = 12
const GRENADE_BASE_DAMAGE: int = 6
const GRENADE_DAMAGE_DIVISOR: int = 2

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
## catalog — данные боя { weapons: { id: { damage, range } }, perks: { id: {...} } }.
static func create_state(units: Array, obstacles: Array = [], catalog: Dictionary = {}) -> Dictionary:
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
		"catalog": normalize_catalog(catalog),
		"active_unit_id": "",
		"round": 1,
		"status": STATUS_ONGOING,
		"log": [],
	}
	return refresh_status(state)


## Каталог боя: { weapons: { id: { damage, range } }, perks: { id: {...} } }.
## Некорректные записи отбрасываются; вход не мутируется.
static func normalize_catalog(catalog: Dictionary) -> Dictionary:
	var weapons: Dictionary = {}
	var weapons_value: Variant = catalog.get("weapons", {})
	if weapons_value is Dictionary:
		for weapon_key in (weapons_value as Dictionary).keys():
			var weapon_id: String = String(weapon_key)
			var weapon_def_value: Dictionary = normalize_weapon_def(
				(weapons_value as Dictionary)[weapon_key]
			)
			if weapon_id.is_empty() or weapon_def_value.is_empty():
				continue
			weapon_def_value["id"] = weapon_id
			weapons[weapon_id] = weapon_def_value
	var perks: Dictionary = {}
	var perks_value: Variant = catalog.get("perks", {})
	if perks_value is Dictionary:
		for perk_key in (perks_value as Dictionary).keys():
			var perk_id: String = String(perk_key)
			var perk_value: Variant = (perks_value as Dictionary)[perk_key]
			if perk_id.is_empty() or not (perk_value is Dictionary):
				continue
			perks[perk_id] = (perk_value as Dictionary).duplicate(true)
	return {"weapons": weapons, "perks": perks}


## Нормализовать оружие: damage и range — целые ≥ 1; иначе {}.
static func normalize_weapon_def(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return {}
	var data: Dictionary = value
	var damage_value: Variant = data.get("damage", null)
	var range_value: Variant = data.get("range", null)
	if not ((damage_value is int or damage_value is float) and (range_value is int or range_value is float)):
		return {}
	var damage: int = int(damage_value)
	var weapon_range: int = int(range_value)
	if damage < 1 or weapon_range < 1:
		return {}
	return {"damage": damage, "range": weapon_range}


## Нормализованное оружие из каталога состояния или {}.
static func weapon_def(state: Dictionary, weapon_id: String) -> Dictionary:
	if weapon_id.is_empty():
		return {}
	var catalog_value: Variant = state.get("catalog", {})
	if not (catalog_value is Dictionary):
		return {}
	var weapons_value: Variant = (catalog_value as Dictionary).get("weapons", {})
	if not (weapons_value is Dictionary):
		return {}
	var def: Dictionary = normalize_weapon_def((weapons_value as Dictionary).get(weapon_id, null))
	if def.is_empty():
		return {}
	def["id"] = weapon_id
	return def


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
		"grenades": maxi(0, int(data.get("grenades", 0))),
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


## В ближнем бою: у живого юнита есть живой враг на ортогонально соседней клетке
## (диагонали не считаются). unit — id юнита или словарь юнита (id/team/cell/hp);
## мёртвый, неизвестный или некорректный юнит → false.
static func is_engaged(state: Dictionary, unit: Variant) -> bool:
	var unit_data: Dictionary = _resolve_unit(state, unit)
	if unit_data.is_empty() or int(unit_data.get("hp", 0)) <= 0:
		return false
	var unit_cell: Variant = unit_data.get("cell", null)
	if not (unit_cell is Vector2i) or not GridCore.in_bounds(unit_cell):
		return false
	var team: String = String(unit_data.get("team", ""))
	var units_value: Variant = state.get("units", [])
	if not (units_value is Array):
		return false
	for other_value in (units_value as Array):
		if not (other_value is Dictionary):
			continue
		var other: Dictionary = other_value
		if int(other.get("hp", 0)) <= 0 or String(other.get("team", "")) == team:
			continue
		var other_cell: Variant = other.get("cell", null)
		if not (other_cell is Vector2i) or not GridCore.in_bounds(other_cell):
			continue
		if grid_distance(unit_cell, other_cell) == MELEE_RANGE:
			return true
	return false


## Перемещение активного юнита в достижимую клетку за 1 AP (до 4 клеток).
## Если юнит выходит из контакта с живым вооружённым врагом, тот совершает
## автоатаку (слабая, с проверкой уклонения цели через check_fn). Без check_fn
## такой побег недоступен. Недопустимый ход возвращает копию без изменений.
static func move_unit(
	state: Dictionary,
	unit_id: String,
	target_cell: Vector2i,
	check_fn: Callable = Callable()
) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var path: Array[Vector2i] = movement_path(state, unit_id, target_cell)
	if path.is_empty():
		return next
	var mover: Dictionary = get_unit(state, unit_id)
	if mover.is_empty():
		return next
	var from_cell: Vector2i = mover.get("cell", GridCore.INVALID_CELL)
	var attackers: Array[Dictionary] = _auto_attackers(state, mover, from_cell, target_cell)
	if not attackers.is_empty() and not check_fn.is_valid():
		return next
	var unit: Dictionary = _find_unit_ref(next, unit_id)
	if unit.is_empty():
		return next
	unit["cell"] = target_cell
	unit["ap"] = maxi(0, int(unit.get("ap", 0)) - MOVE_COST)
	_append_log(next, {
		"type": "move",
		"unit_id": unit_id,
		"from": from_cell,
		"to": target_cell,
	})
	if not attackers.is_empty():
		_apply_auto_attacks(next, unit_id, attackers, check_fn)
	return refresh_status(next)


## Доступен ли выстрел (обычный/прицельный) по цели прямо сейчас: без броска и RNG.
## Учитывает все ограничения resolve_shot, включая запрет firearms в ближнем бою.
static func can_shoot(
	state: Dictionary,
	attacker_id: String,
	target_id: String,
	aimed: bool = false
) -> bool:
	return not _shot_plan(state, attacker_id, target_id, aimed).is_empty()


## Параметры доступного выстрела без RNG/изменения состояния (для прогноза T-014).
static func shot_plan(
	state: Dictionary,
	attacker_id: String,
	target_id: String,
	aimed: bool = false
) -> Dictionary:
	return _shot_plan(state, attacker_id, target_id, aimed)


## Параметры доступного ближнего боя без RNG/изменения состояния (для прогноза T-014).
static func melee_plan(state: Dictionary, attacker_id: String, target_id: String) -> Dictionary:
	return _melee_plan(state, attacker_id, target_id)


## Выстрел активного юнита по живому врагу: 1 AP (прицельный — 2 AP).
## Проверка firearms через check_fn (в игре — Game.check); сложность 10 + укрытие,
## прицельный — модификатор −2 и +2 к урону. Успех — урон оружия, крит — ×2,
## крит. провал — 0 урона и клин. Недоступно при заклинивании, в ближнем бою
## (враг на ортогонально соседней клетке), без LOS или вне дальности.
## Недопустимое действие возвращает равную копию состояния без вызова проверки.
static func resolve_shot(
	state: Dictionary,
	attacker_id: String,
	target_id: String,
	aimed: bool = false,
	check_fn: Callable = Callable()
) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var plan: Dictionary = _shot_plan(state, attacker_id, target_id, aimed)
	if plan.is_empty():
		return next
	var attacker: Dictionary = plan["attacker"]
	var target: Dictionary = plan["target"]
	var weapon: Dictionary = plan["weapon"]
	var difficulty: int = int(plan["difficulty"])
	var modifier: int = int(plan["modifier"])
	var check: Dictionary = _run_check(
		check_fn, _actor_for(attacker), &"firearms", difficulty, &"", modifier
	)
	if check.is_empty():
		return next
	var outcome: int = int(check["outcome"])
	var base_damage: int = int(weapon.get("damage", 0))
	if aimed:
		base_damage += AIMED_DAMAGE_BONUS
	var damage: int = _outcome_damage(outcome, base_damage)
	var jammed_now: bool = outcome == SkillCheckCore.Outcome.CRITICAL_FAILURE
	var attacker_ref: Dictionary = _find_unit_ref(next, attacker_id)
	attacker_ref["ap"] = maxi(0, int(attacker_ref.get("ap", 0)) - int(plan["ap_cost"]))
	if jammed_now:
		attacker_ref["jammed"] = true
	var target_hp: int = int(target.get("hp", 0))
	if damage > 0:
		target_hp = _apply_damage(next, target_id, damage)
	_append_log(next, {
		"type": "shot",
		"attacker_id": attacker_id,
		"target_id": target_id,
		"weapon_id": String(weapon.get("id", "")),
		"aimed": aimed,
		"difficulty": difficulty,
		"modifier": modifier,
		"die": int(check["die"]),
		"total": int(check["total"]),
		"outcome": outcome,
		"damage": damage,
		"jammed": jammed_now,
		"target_hp": target_hp,
	})
	return refresh_status(next)


## Ближний бой активного юнита: 1 AP, цель — живой враг на ортогонально соседней клетке.
## Проверка melee против сложности 10 через check_fn; LOS и укрытие не учитываются.
## Успех — урон оружия с поправкой CharacterRules.melee_damage (strong/weak), крит — ×2;
## крит. провал не клинит оружие. Недопустимое действие — равная копия без проверки.
static func resolve_melee(
	state: Dictionary,
	attacker_id: String,
	target_id: String,
	check_fn: Callable = Callable()
) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var plan: Dictionary = _melee_plan(state, attacker_id, target_id)
	if plan.is_empty():
		return next
	var attacker: Dictionary = plan["attacker"]
	var target: Dictionary = plan["target"]
	var weapon: Dictionary = plan["weapon"]
	var difficulty: int = int(plan["difficulty"])
	var actor: Dictionary = _actor_for(attacker)
	var check: Dictionary = _run_check(check_fn, actor, &"melee", difficulty, &"", 0)
	if check.is_empty():
		return next
	var outcome: int = int(check["outcome"])
	var base_damage: int = CharacterCore.melee_damage(
		int(weapon.get("damage", 0)), actor, _perk_defs(state)
	)
	var damage: int = _outcome_damage(outcome, base_damage)
	var attacker_ref: Dictionary = _find_unit_ref(next, attacker_id)
	attacker_ref["ap"] = maxi(0, int(attacker_ref.get("ap", 0)) - MELEE_AP_COST)
	var target_hp: int = int(target.get("hp", 0))
	if damage > 0:
		target_hp = _apply_damage(next, target_id, damage)
	_append_log(next, {
		"type": "melee",
		"attacker_id": attacker_id,
		"target_id": target_id,
		"weapon_id": String(weapon.get("id", "")),
		"difficulty": difficulty,
		"die": int(check["die"]),
		"total": int(check["total"]),
		"outcome": outcome,
		"damage": damage,
		"target_hp": target_hp,
	})
	return refresh_status(next)


## Доступен ли толчок юнитом unit_id цели target_id прямо сейчас (без RNG).
static func can_push(state: Dictionary, unit_id: String, target_id: String) -> bool:
	return not _push_plan(state, unit_id, target_id).is_empty()


## Параметры доступного толчка { from, to } без RNG/изменения состояния.
static func push_plan(state: Dictionary, unit_id: String, target_id: String) -> Dictionary:
	return _push_plan(state, unit_id, target_id)


## Толчок активного юнита: 1 AP, проверка strength против сложности
## 10 + min(СИЛ толкающего, СИЛ цели) (СИЛ с учётом strong/weak); правило
## одинаково для игрока и врагов. Успех/крит. успех сдвигает выбранного живого
## врага на ортогонально соседней клетке на 1 клетку прямо от толкающего, если
## клетка в пределах сетки, свободна и проходима; провал оставляет цель на месте.
## Валидная попытка тратит 1 AP в любом случае, не наносит урона, не требует
## оружия и не вызывает автоатаку. Недопустимое действие возвращает равную копию.
static func resolve_push(
	state: Dictionary,
	unit_id: String,
	target_id: String,
	check_fn: Callable = Callable()
) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var plan: Dictionary = _push_plan(state, unit_id, target_id)
	if plan.is_empty():
		return next
	var pusher: Dictionary = get_unit(state, unit_id)
	var target: Dictionary = get_unit(state, target_id)
	var pusher_actor: Dictionary = _actor_for(pusher)
	var target_actor: Dictionary = _actor_for(target)
	var difficulty: int = _opposed_attribute_difficulty(
		state, pusher_actor, target_actor, &"strength", PUSH_BASE_DIFFICULTY
	)
	var check: Dictionary = _run_check(
		check_fn, pusher_actor, &"strength", difficulty, &"", 0
	)
	if check.is_empty():
		return next
	var outcome: int = int(check["outcome"])
	var success: bool = outcome == SkillCheckCore.Outcome.SUCCESS or outcome == SkillCheckCore.Outcome.CRITICAL_SUCCESS
	var pusher_ref: Dictionary = _find_unit_ref(next, unit_id)
	if pusher_ref.is_empty():
		return next
	pusher_ref["ap"] = maxi(0, int(pusher_ref.get("ap", 0)) - PUSH_AP_COST)
	var from_cell: Vector2i = plan["from"]
	var to_cell: Vector2i = plan["to"] if success else from_cell
	if success:
		var target_ref: Dictionary = _find_unit_ref(next, target_id)
		if target_ref.is_empty():
			return next
		target_ref["cell"] = plan["to"]
	_append_log(next, {
		"type": "push",
		"attacker_id": unit_id,
		"target_id": target_id,
		"difficulty": difficulty,
		"die": int(check["die"]),
		"total": int(check["total"]),
		"outcome": outcome,
		"success": success,
		"from": from_cell,
		"to": to_cell,
	})
	return next


## Доступен ли бросок гранаты юнитом unit_id в клетку target_cell прямо сейчас
## (без броска, RNG и расхода гранаты). Активный живой юнит, AP ≥ 2, есть гранаты,
## цель в сетке, не препятствие и на манхэттенской дистанции 1..GRENADE_RANGE;
## живые юниты в целевой клетке допустимы, LOS не требуется.
static func can_throw_grenade(state: Dictionary, unit_id: String, target_cell: Vector2i) -> bool:
	return not _grenade_plan(state, unit_id, target_cell).is_empty()


## Клетки взрыва вокруг центра: сам центр и ортогональные соседи в пределах сетки
## (радиус 1, манхэттенское расстояние); порядок — центр, С, В, Ю, З.
static func grenade_blast_cells(center_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if not GridCore.in_bounds(center_cell):
		return cells
	cells.append(center_cell)
	for offset in NEIGHBOR_OFFSETS:
		var cell: Vector2i = center_cell + offset
		if GridCore.in_bounds(cell):
			cells.append(cell)
	return cells


## Возможные фактические клетки взрыва при провале для направлений NEIGHBOR_OFFSETS
## (индекс 0..3 — С, В, Ю, З). Непроходимая клетка (вне сетки, препятствие или живой
## юнит) оставляет гранату в target_cell.
static func grenade_scatter_cells(state: Dictionary, target_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if not GridCore.in_bounds(target_cell):
		return cells
	for offset in NEIGHBOR_OFFSETS:
		var candidate: Vector2i = target_cell + offset
		if is_cell_blocked(state, candidate):
			cells.append(target_cell)
		else:
			cells.append(candidate)
	return cells


## Бросок гранаты активным юнитом: 2 AP, дальность GRENADE_RANGE (4), радиус взрыва
## GRENADE_RADIUS (1). Проверка throwing (основной) + половина explosives (вторичный)
## против GRENADE_DIFFICULTY (12) через check_fn. Успех/крит. успех — эпицентр в
## target_cell; провал — разброс на 1 клетку в направлении NEIGHBOR_OFFSETS[
## rng.randi_range(0, 3)] (непроходимая клетка — остаётся в target_cell); крит. провал —
## эпицентр в клетке бросившего. Урон в эпицентре GRENADE_BASE_DAMAGE (6) + floor(explosives / 2),
## соседям — половина с округлением вниз; задевает всех живых юнитов, включая союзников
## и бросавшего. Граната расходуется, AP списывается при любом исходе валидной попытки.
## Без валидных check_fn и rng, при недопустимом действии или битом результате проверки —
## равная копия состояния без вызова проверки/RNG. После урона — refresh_status.
static func resolve_grenade(
	state: Dictionary,
	unit_id: String,
	target_cell: Vector2i,
	check_fn: Callable = Callable(),
	rng: RandomNumberGenerator = null
) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	var plan: Dictionary = _grenade_plan(state, unit_id, target_cell)
	if plan.is_empty() or not check_fn.is_valid() or rng == null:
		return next
	var thrower: Dictionary = plan["thrower"]
	var actor: Dictionary = _actor_for(thrower)
	var difficulty: int = GRENADE_DIFFICULTY
	var check: Dictionary = _run_check(
		check_fn, actor, &"throwing", difficulty, &"explosives", 0
	)
	if check.is_empty():
		return next
	var outcome: int = int(check["outcome"])
	var explosion: Dictionary = _grenade_impact(state, plan["from"], target_cell, outcome, rng)
	var center: Vector2i = explosion["center"]
	var scattered: bool = bool(explosion["scattered"])
	var thrower_ref: Dictionary = _find_unit_ref(next, unit_id)
	if thrower_ref.is_empty():
		return next
	thrower_ref["ap"] = maxi(0, int(thrower_ref.get("ap", 0)) - GRENADE_AP_COST)
	thrower_ref["grenades"] = maxi(0, int(thrower_ref.get("grenades", 0)) - 1)
	var full_damage: int = _grenade_full_damage(actor)
	var hits: Array = _grenade_hits(next, center, full_damage)
	_append_log(next, {
		"type": "grenade",
		"attacker_id": unit_id,
		"target_cell": target_cell,
		"difficulty": difficulty,
		"die": int(check["die"]),
		"total": int(check["total"]),
		"outcome": outcome,
		"scattered": scattered,
		"center": center,
		"damage": full_damage,
		"hits": hits,
	})
	return refresh_status(next)


## Доступна ли починка клина юниту прямо сейчас (без броска/RNG).
static func can_repair_jam(state: Dictionary, unit_id: String) -> bool:
	if not _can_act(state, unit_id):
		return false
	var unit: Dictionary = get_unit(state, unit_id)
	if int(unit.get("ap", 0)) < JAM_REPAIR_AP_COST:
		return false
	return bool(unit.get("jammed", false)) and not bool(unit.get("jammed_until_end", false))


## Починка клина: 1 AP, проверка mechanics (основной) + половина firearms (вторичный)
## против сложности 12 через check_fn. Успех снимает клин; крит. успех возвращает 1 AP;
## провал обнуляет оставшиеся AP; крит. провал обнуляет AP и клинит до конца боя.
## Недоступна без клина, при клине до конца боя, без AP или не в свой ход.
static func repair_jam(state: Dictionary, unit_id: String, check_fn: Callable = Callable()) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	if not _can_act(state, unit_id):
		return next
	var unit: Dictionary = get_unit(state, unit_id)
	if int(unit.get("ap", 0)) < JAM_REPAIR_AP_COST:
		return next
	if not bool(unit.get("jammed", false)) or bool(unit.get("jammed_until_end", false)):
		return next
	var difficulty: int = JAM_REPAIR_DIFFICULTY
	var check: Dictionary = _run_check(
		check_fn, _actor_for(unit), &"mechanics", difficulty, &"firearms", 0
	)
	if check.is_empty():
		return next
	var outcome: int = int(check["outcome"])
	var unit_ref: Dictionary = _find_unit_ref(next, unit_id)
	var ap_after: int = maxi(0, int(unit_ref.get("ap", 0)) - JAM_REPAIR_AP_COST)
	var repaired: bool = false
	var jammed_until_end: bool = bool(unit_ref.get("jammed_until_end", false))
	var ap_restored: int = 0
	if outcome == SkillCheckCore.Outcome.CRITICAL_FAILURE:
		jammed_until_end = true
		ap_after = 0
	elif outcome == SkillCheckCore.Outcome.FAILURE:
		ap_after = 0
	else:
		repaired = true
		unit_ref["jammed"] = false
		unit_ref["jammed_until_end"] = false
		if outcome == SkillCheckCore.Outcome.CRITICAL_SUCCESS:
			ap_restored = mini(JAM_REPAIR_AP_REFUND, MAX_AP - ap_after)
			ap_after += ap_restored
	if not repaired:
		unit_ref["jammed"] = true
		unit_ref["jammed_until_end"] = jammed_until_end
	unit_ref["ap"] = ap_after
	_append_log(next, {
		"type": "repair_jam",
		"unit_id": unit_id,
		"difficulty": difficulty,
		"die": int(check["die"]),
		"total": int(check["total"]),
		"outcome": outcome,
		"repaired": repaired,
		"jammed": bool(unit_ref.get("jammed", false)),
		"jammed_until_end": bool(unit_ref.get("jammed_until_end", false)),
		"ap": ap_after,
		"ap_restored": ap_restored,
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


## Публичные производные данные правил для прогноза/подсветки UI (T-014):
## без RNG, без вызова проверок и без изменения состояния.
static func line_cells(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	return _line_cells(from_cell, to_cell)


static func opposed_difficulty(
	state: Dictionary,
	actor: Dictionary,
	opponent: Dictionary,
	attribute: StringName,
	base_difficulty: int
) -> int:
	return _opposed_attribute_difficulty(state, actor, opponent, attribute, base_difficulty)


static func actor_for(unit: Dictionary) -> Dictionary:
	return _actor_for(unit)


static func perk_defs(state: Dictionary) -> Dictionary:
	return _perk_defs(state)


static func outcome_damage(outcome: int, base_damage: int) -> int:
	return _outcome_damage(outcome, base_damage)


static func grenade_full_damage(actor: Dictionary) -> int:
	return _grenade_full_damage(actor)


static func grenade_half_damage(full_damage: int) -> int:
	return floori(float(full_damage) / float(GRENADE_DAMAGE_DIVISOR))


static func auto_attack_damage(
	base_damage: int,
	attacker_actor: Dictionary,
	perk_defs: Dictionary
) -> int:
	var normal_damage: int = CharacterCore.melee_damage(base_damage, attacker_actor, perk_defs)
	return maxi(1, floori(float(normal_damage) / float(AUTO_ATTACK_DAMAGE_DIVISOR)))


## Живые вооружённые враги, которые автоатакуют при перемещении unit_id в target_cell.
static func auto_attackers_for_move(
	state: Dictionary,
	unit_id: String,
	target_cell: Vector2i
) -> Array[Dictionary]:
	if movement_path(state, unit_id, target_cell).is_empty():
		return []
	var mover: Dictionary = get_unit(state, unit_id)
	if mover.is_empty():
		return []
	var from_cell: Vector2i = mover.get("cell", GridCore.INVALID_CELL)
	return _auto_attackers(state, mover, from_cell, target_cell)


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


## Проверка доступности ближнего боя и его параметры (без RNG и без вызова check_fn).
static func _melee_plan(state: Dictionary, attacker_id: String, target_id: String) -> Dictionary:
	if not _can_act(state, attacker_id):
		return {}
	var attacker: Dictionary = get_unit(state, attacker_id)
	if int(attacker.get("ap", 0)) < MELEE_AP_COST:
		return {}
	var weapon: Dictionary = weapon_def(state, String(attacker.get("weapon_id", "")))
	if weapon.is_empty():
		return {}
	var target: Dictionary = _enemy_target(state, attacker, target_id)
	if target.is_empty():
		return {}
	var from_cell: Vector2i = attacker.get("cell", GridCore.INVALID_CELL)
	var to_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
	if not GridCore.in_bounds(from_cell) or not GridCore.in_bounds(to_cell):
		return {}
	if grid_distance(from_cell, to_cell) != MELEE_RANGE:
		return {}
	return {
		"attacker": attacker,
		"target": target,
		"weapon": weapon,
		"difficulty": BASE_ATTACK_DIFFICULTY,
		"ap_cost": MELEE_AP_COST,
	}


## Проверка доступности выстрела и его параметры (без RNG и без вызова check_fn).
static func _shot_plan(
	state: Dictionary,
	attacker_id: String,
	target_id: String,
	aimed: bool
) -> Dictionary:
	if not _can_act(state, attacker_id):
		return {}
	var attacker: Dictionary = get_unit(state, attacker_id)
	var ap_cost: int = AIMED_AP_COST if aimed else SHOT_AP_COST
	if int(attacker.get("ap", 0)) < ap_cost:
		return {}
	if bool(attacker.get("jammed", false)):
		return {}
	if is_engaged(state, attacker):
		return {}
	var weapon: Dictionary = weapon_def(state, String(attacker.get("weapon_id", "")))
	if weapon.is_empty():
		return {}
	var target: Dictionary = _enemy_target(state, attacker, target_id)
	if target.is_empty():
		return {}
	var from_cell: Vector2i = attacker.get("cell", GridCore.INVALID_CELL)
	var to_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
	if not GridCore.in_bounds(from_cell) or not GridCore.in_bounds(to_cell) or from_cell == to_cell:
		return {}
	var distance: int = grid_distance(from_cell, to_cell)
	if distance > int(weapon.get("range", 0)):
		return {}
	if not has_los(state, from_cell, to_cell):
		return {}
	var cover: int = cover_bonus(state, from_cell, to_cell)
	return {
		"attacker": attacker,
		"target": target,
		"weapon": weapon,
		"difficulty": BASE_ATTACK_DIFFICULTY + cover,
		"modifier": AIMED_MODIFIER if aimed else 0,
		"ap_cost": ap_cost,
		"cover_bonus": cover,
	}


## Живые вооружённые враги, из контакта с которыми выходит mover (порядок очереди хода).
static func _auto_attackers(
	state: Dictionary,
	mover: Dictionary,
	from_cell: Vector2i,
	target_cell: Vector2i
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var mover_id: String = String(mover.get("id", ""))
	var mover_team: String = String(mover.get("team", ""))
	for other_id in turn_order(state):
		if other_id == mover_id:
			continue
		var other: Dictionary = get_unit(state, other_id)
		if other.is_empty() or int(other.get("hp", 0)) <= 0:
			continue
		if String(other.get("team", "")) == mover_team:
			continue
		var other_cell: Variant = other.get("cell", null)
		if not (other_cell is Vector2i) or not GridCore.in_bounds(other_cell):
			continue
		if grid_distance(from_cell, other_cell) != MELEE_RANGE:
			continue
		if grid_distance(target_cell, other_cell) == MELEE_RANGE:
			continue
		if weapon_def(state, String(other.get("weapon_id", ""))).is_empty():
			continue
		result.append(other)
	return result


## Автоатаки при выходе из контакта: цель уклоняется проверкой agility, иначе
## получает слабый урон (половина обычного ближнего урона, вниз, не ниже 1).
## Порядок атакующих детерминирован (_auto_attackers); при гибели цели атаки прекращаются.
static func _apply_auto_attacks(
	next: Dictionary,
	mover_id: String,
	attackers: Array[Dictionary],
	check_fn: Callable
) -> void:
	for attacker_value in attackers:
		var target: Dictionary = get_unit(next, mover_id)
		if target.is_empty() or int(target.get("hp", 0)) <= 0:
			break
		var attacker: Dictionary = get_unit(next, String(attacker_value.get("id", "")))
		if attacker.is_empty() or int(attacker.get("hp", 0)) <= 0:
			continue
		var weapon: Dictionary = weapon_def(next, String(attacker.get("weapon_id", "")))
		if weapon.is_empty():
			continue
		var target_actor: Dictionary = _actor_for(target)
		var attacker_actor: Dictionary = _actor_for(attacker)
		var difficulty: int = _opposed_attribute_difficulty(
			next, target_actor, attacker_actor, &"agility", DODGE_BASE_DIFFICULTY
		)
		var check: Dictionary = _run_check(
			check_fn, target_actor, &"agility", difficulty, &"", 0
		)
		if check.is_empty():
			continue
		var outcome: int = int(check["outcome"])
		var dodged: bool = outcome == SkillCheckCore.Outcome.SUCCESS or outcome == SkillCheckCore.Outcome.CRITICAL_SUCCESS
		var damage: int = 0
		var target_hp: int = int(target.get("hp", 0))
		if not dodged:
			damage = auto_attack_damage(
				int(weapon.get("damage", 0)), attacker_actor, _perk_defs(next)
			)
			target_hp = _apply_damage(next, mover_id, damage)
		_append_log(next, {
			"type": "auto_attack",
			"attacker_id": String(attacker.get("id", "")),
			"target_id": mover_id,
			"weapon_id": String(weapon.get("id", "")),
			"difficulty": difficulty,
			"die": int(check["die"]),
			"total": int(check["total"]),
			"outcome": outcome,
			"dodged": dodged,
			"damage": damage,
			"target_hp": target_hp,
		})


## Сложность встречной проверки атрибута: base + min(значение актора, значение соперника)
## с учётом перков, меняющих сами показатели (strong/weak). При равных/меньших
## значениях шанс успеха не ниже 50% (в т.ч. unlucky: −1 к броску → порог 11).
static func _opposed_attribute_difficulty(
	state: Dictionary,
	actor: Dictionary,
	opponent: Dictionary,
	attribute: StringName,
	base_difficulty: int
) -> int:
	var perk_defs: Dictionary = _perk_defs(state)
	var actor_value: int = CharacterCore.effective_attribute(actor, attribute, perk_defs)
	var opponent_value: int = CharacterCore.effective_attribute(opponent, attribute, perk_defs)
	return base_difficulty + mini(actor_value, opponent_value)


## Проверка доступности толчка и клетки сдвига (без изменения состояния и без RNG).
static func _push_plan(state: Dictionary, unit_id: String, target_id: String) -> Dictionary:
	if not _can_act(state, unit_id):
		return {}
	var pusher: Dictionary = get_unit(state, unit_id)
	if int(pusher.get("ap", 0)) < PUSH_AP_COST:
		return {}
	var target: Dictionary = _enemy_target(state, pusher, target_id)
	if target.is_empty():
		return {}
	var from_cell: Vector2i = pusher.get("cell", GridCore.INVALID_CELL)
	var target_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
	if not GridCore.in_bounds(from_cell) or not GridCore.in_bounds(target_cell):
		return {}
	var direction: Vector2i = target_cell - from_cell
	if grid_distance(from_cell, target_cell) != MELEE_RANGE:
		return {}
	var destination: Vector2i = target_cell
	for _step in range(PUSH_DISTANCE):
		destination += direction
		if is_cell_blocked(state, destination):
			return {}
	return {"from": target_cell, "to": destination}


## Проверка доступности броска гранаты (без броска, RNG и изменения состояния).
static func _grenade_plan(state: Dictionary, unit_id: String, target_cell: Vector2i) -> Dictionary:
	if not _can_act(state, unit_id):
		return {}
	var thrower: Dictionary = get_unit(state, unit_id)
	if int(thrower.get("ap", 0)) < GRENADE_AP_COST:
		return {}
	if int(thrower.get("grenades", 0)) <= 0:
		return {}
	var from_cell: Vector2i = thrower.get("cell", GridCore.INVALID_CELL)
	if not GridCore.in_bounds(from_cell) or not GridCore.in_bounds(target_cell):
		return {}
	var distance: int = grid_distance(from_cell, target_cell)
	if distance < 1 or distance > GRENADE_RANGE:
		return {}
	if not obstacle_at(state, target_cell).is_empty():
		return {}
	return {"thrower": thrower, "from": from_cell}


## Фактический эпицентр гранаты: цель, клетка разброса (только провал) или бросавший (крит. провал).
static func _grenade_impact(
	state: Dictionary,
	from_cell: Vector2i,
	target_cell: Vector2i,
	outcome: int,
	rng: RandomNumberGenerator
) -> Dictionary:
	var center: Vector2i = target_cell
	var scattered: bool = false
	if outcome == SkillCheckCore.Outcome.FAILURE:
		var scatter_cells: Array[Vector2i] = grenade_scatter_cells(state, target_cell)
		center = scatter_cells[rng.randi_range(0, scatter_cells.size() - 1)]
		scattered = center != target_cell
	elif outcome == SkillCheckCore.Outcome.CRITICAL_FAILURE:
		center = from_cell
	return {"center": center, "scattered": scattered}


## Полный урон гранаты в эпицентре: 6 + floor(explosives / 2).
static func _grenade_full_damage(actor: Dictionary) -> int:
	var explosives: int = CharacterCore.actor_value(actor, &"explosives")
	return GRENADE_BASE_DAMAGE + floori(float(explosives) / float(GRENADE_DAMAGE_DIVISOR))


## Нанести урон всем живым юнитам в радиусе GRENADE_RADIUS от эпицентра (мутирует next),
## вернуть список попаданий в порядке turn_order.
static func _grenade_hits(next: Dictionary, center: Vector2i, full_damage: int) -> Array:
	var half_damage: int = grenade_half_damage(full_damage)
	var hits: Array = []
	for other_id in turn_order(next):
		var other: Dictionary = get_unit(next, other_id)
		var other_cell: Vector2i = other.get("cell", GridCore.INVALID_CELL)
		var distance: int = grid_distance(other_cell, center)
		if distance > GRENADE_RADIUS:
			continue
		var damage: int = full_damage if distance == 0 else half_damage
		var hp_after: int = _apply_damage(next, other_id, damage)
		hits.append({
			"unit_id": other_id,
			"cell": other_cell,
			"damage": damage,
			"hp": hp_after,
		})
	return hits


## Словарь юнита по id или по переданному словарю (для is_engaged); иначе {}.
static func _resolve_unit(state: Dictionary, unit: Variant) -> Dictionary:
	if unit is String or unit is StringName:
		return get_unit(state, String(unit))
	if unit is Dictionary:
		var unit_data: Dictionary = unit
		var unit_id: String = String(unit_data.get("id", ""))
		if not unit_id.is_empty():
			var stored: Dictionary = get_unit(state, unit_id)
			if not stored.is_empty():
				return stored
		return unit_data
	return {}


## Живой враг-цель или {} (не сам атакующий, не союзник, не мёртвый).
static func _enemy_target(state: Dictionary, attacker: Dictionary, target_id: String) -> Dictionary:
	if target_id.is_empty() or target_id == String(attacker.get("id", "")):
		return {}
	var target: Dictionary = get_unit(state, target_id)
	if target.is_empty() or int(target.get("hp", 0)) <= 0:
		return {}
	if String(target.get("team", "")) == String(attacker.get("team", "")):
		return {}
	return target


## Юнит может действовать: бой идёт, это активный живой юнит.
static func _can_act(state: Dictionary, unit_id: String) -> bool:
	if String(state.get("status", "")) != STATUS_ONGOING:
		return false
	if unit_id.is_empty() or unit_id != active_unit_id(state):
		return false
	var unit: Dictionary = get_unit(state, unit_id)
	return not unit.is_empty() and int(unit.get("hp", 0)) > 0


## Манхэттенская дистанция в клетках (движение и дальность — ортогональные).
static func grid_distance(from_cell: Vector2i, to_cell: Vector2i) -> int:
	return absi(from_cell.x - to_cell.x) + absi(from_cell.y - to_cell.y)


static func _outcome_damage(outcome: int, base_damage: int) -> int:
	if outcome == SkillCheckCore.Outcome.SUCCESS:
		return base_damage
	if outcome == SkillCheckCore.Outcome.CRITICAL_SUCCESS:
		return base_damage * CRIT_DAMAGE_MULTIPLIER
	return 0


static func _apply_damage(next: Dictionary, target_id: String, damage: int) -> int:
	var target_ref: Dictionary = _find_unit_ref(next, target_id)
	if target_ref.is_empty():
		return 0
	var hp: int = maxi(0, int(target_ref.get("hp", 0)) - maxi(0, damage))
	target_ref["hp"] = hp
	return hp


## Вызвать check_fn по контракту Game.check и вернуть безопасный результат или {}.
static func _run_check(
	check_fn: Callable,
	actor: Dictionary,
	primary: StringName,
	difficulty: int,
	secondary: StringName = &"",
	extra_modifier: int = 0
) -> Dictionary:
	if not check_fn.is_valid():
		return {}
	var raw: Variant = check_fn.call(actor, primary, difficulty, secondary, extra_modifier)
	if not (raw is Dictionary):
		return {}
	var result: Dictionary = raw
	var outcome_value: Variant = result.get("outcome", null)
	if not (outcome_value is int or outcome_value is float):
		return {}
	var outcome: int = int(outcome_value)
	if outcome < SkillCheckCore.Outcome.CRITICAL_FAILURE or outcome > SkillCheckCore.Outcome.CRITICAL_SUCCESS:
		return {}
	var die_value: Variant = result.get("die", 0)
	var total_value: Variant = result.get("total", 0)
	var die: int = int(die_value) if die_value is int or die_value is float else 0
	var total: int = int(total_value) if total_value is int or total_value is float else 0
	return {"outcome": outcome, "die": die, "total": total, "difficulty": difficulty}


static func _actor_for(unit: Dictionary) -> Dictionary:
	var attributes: Variant = unit.get("attributes", {})
	var skills: Variant = unit.get("skills", {})
	var perks: Variant = unit.get("perks", [])
	return {
		"attributes": attributes.duplicate(true) if attributes is Dictionary else {},
		"skills": skills.duplicate(true) if skills is Dictionary else {},
		"perks": perks.duplicate() if perks is Array else [],
	}


static func _perk_defs(state: Dictionary) -> Dictionary:
	var catalog_value: Variant = state.get("catalog", {})
	if not (catalog_value is Dictionary):
		return {}
	var perks_value: Variant = (catalog_value as Dictionary).get("perks", {})
	if not (perks_value is Dictionary):
		return {}
	return perks_value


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
