class_name CombatAIPlanner
extends RefCounted
## Чистая оценка вариантов для ИИ (T-013): цель выстрела, клетка гранаты, позиция.
## Никаких бросков/RNG/check_fn: только состояние и публичные запросы CombatState.
## Переборы детерминированы; при равенстве побеждает первый кандидат по порядку обхода.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")

const SHOOT_FUTURE_BONUS: int = 120
const MELEE_FUTURE_BONUS: int = 90
const COVER_POSITION_BONUS: int = 6
const DISTANCE_COST: int = 3
const GRENADE_CENTER_SCORE: int = 10
const GRENADE_NEIGHBOR_SCORE: int = 4


## Лучшая цель обычного выстрела: без укрытия, с шансом добить, ближе и с меньшим HP.
static func best_shoot_target(state: Dictionary, unit_id: String) -> String:
	var unit: Dictionary = CombatCore.get_unit(state, unit_id)
	var weapon: Dictionary = CombatCore.weapon_def(state, String(unit.get("weapon_id", "")))
	if _shoot_unavailable(unit, weapon):
		return ""
	var best_id: String = ""
	var best_score: int = -1000000
	var from_cell: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	for target in opponents(state, unit):
		var target_id: String = String(target.get("id", ""))
		if not CombatCore.can_shoot(state, unit_id, target_id, false):
			continue
		var target_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
		var cover: int = CombatCore.cover_bonus(state, from_cell, target_cell)
		var target_hp: int = int(target.get("hp", 0))
		var score: int = -target_hp * 2 - CombatCore.grid_distance(from_cell, target_cell)
		if cover == 0:
			score += 20
		if target_hp <= int(weapon.get("damage", 0)):
			score += 100
		if score > best_score:
			best_score = score
			best_id = target_id
	return best_id


static func _shoot_unavailable(unit: Dictionary, weapon: Dictionary) -> bool:
	if weapon.is_empty() or bool(unit.get("jammed", false)):
		return true
	return int(unit.get("ap", 0)) < CombatCore.SHOT_AP_COST


static func can_kill_with_shot(state: Dictionary, weapon: Dictionary, target_id: String) -> bool:
	var target: Dictionary = CombatCore.get_unit(state, target_id)
	if target.is_empty() or weapon.is_empty():
		return false
	return int(target.get("hp", 0)) <= int(weapon.get("damage", 0))


## Клетка для гранаты: есть живые враги в радиусе взрыва, нет своих (включая бросавшего)
## ни при успехе, ни при любом варианте разброса; приоритет — враг в эпицентре.
static func best_grenade_target(
	state: Dictionary,
	unit_id: String,
	unit: Dictionary,
	rng: RandomNumberGenerator
) -> Vector2i:
	if rng == null or int(unit.get("ap", 0)) < CombatCore.GRENADE_AP_COST:
		return GridCore.INVALID_CELL
	if int(unit.get("grenades", 0)) <= 0:
		return GridCore.INVALID_CELL
	var best_cell: Vector2i = GridCore.INVALID_CELL
	var best_score: int = 0
	for x in range(GridCore.WIDTH):
		for y in range(GridCore.HEIGHT):
			var cell := Vector2i(x, y)
			if not CombatCore.can_throw_grenade(state, unit_id, cell):
				continue
			if not _grenade_is_safe(state, unit, cell):
				continue
			var score: int = _grenade_score(state, unit, cell)
			if score > best_score:
				best_score = score
				best_cell = cell
	return best_cell


static func _grenade_is_safe(
	state: Dictionary,
	thrower: Dictionary,
	target_cell: Vector2i
) -> bool:
	var centers: Array[Vector2i] = [target_cell]
	for scatter_cell in CombatCore.grenade_scatter_cells(state, target_cell):
		if not centers.has(scatter_cell):
			centers.append(scatter_cell)
	var team: String = String(thrower.get("team", ""))
	for center in centers:
		for cell in CombatCore.grenade_blast_cells(center):
			var occupant: Dictionary = CombatCore.unit_at(state, cell)
			if not occupant.is_empty() and String(occupant.get("team", "")) == team:
				return false
	return true


static func _grenade_score(
	state: Dictionary,
	unit: Dictionary,
	target_cell: Vector2i
) -> int:
	var team: String = String(unit.get("team", ""))
	var score: int = 0
	for cell in CombatCore.grenade_blast_cells(target_cell):
		var occupant: Dictionary = CombatCore.unit_at(state, cell)
		if occupant.is_empty() or String(occupant.get("team", "")) == team:
			continue
		score += GRENADE_CENTER_SCORE if cell == target_cell else GRENADE_NEIGHBOR_SCORE
	return score


## Лучшая достижимая клетка: открывает выстрел/ближний бой на оставшиеся AP,
## даёт укрытие и сокращает дистанцию до ближайшего врага. Текущая клетка — база.
static func best_move(state: Dictionary, unit_id: String, unit: Dictionary) -> Vector2i:
	var reachable: Array[Vector2i] = CombatCore.reachable_cells(state, unit_id)
	if reachable.is_empty():
		return GridCore.INVALID_CELL
	var current_cell: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	var remaining_ap: int = int(unit.get("ap", 0)) - CombatCore.MOVE_COST
	var best_cell: Vector2i = GridCore.INVALID_CELL
	var best_score: int = _position_score(state, unit, current_cell, remaining_ap)
	for cell in reachable:
		var score: int = _position_score(state, unit, cell, remaining_ap)
		if score > best_score:
			best_score = score
			best_cell = cell
	return best_cell


static func _position_score(
	state: Dictionary,
	unit: Dictionary,
	cell: Vector2i,
	remaining_ap: int
) -> int:
	var targets: Array[Dictionary] = opponents(state, unit)
	if targets.is_empty():
		return 0
	var nearest_cell: Vector2i = GridCore.INVALID_CELL
	var nearest_distance: int = 1000000
	for target in targets:
		var target_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
		var distance: int = CombatCore.grid_distance(cell, target_cell)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_cell = target_cell
	var score: int = -nearest_distance * DISTANCE_COST
	score += CombatCore.cover_bonus(state, nearest_cell, cell) * COVER_POSITION_BONUS
	if _can_shoot_from(state, unit, cell, remaining_ap):
		score += SHOOT_FUTURE_BONUS
	if _can_melee_from(state, unit, cell, remaining_ap):
		score += MELEE_FUTURE_BONUS
	return score


static func _can_shoot_from(
	state: Dictionary,
	unit: Dictionary,
	cell: Vector2i,
	remaining_ap: int
) -> bool:
	if remaining_ap < CombatCore.SHOT_AP_COST or bool(unit.get("jammed", false)):
		return false
	var weapon: Dictionary = CombatCore.weapon_def(state, String(unit.get("weapon_id", "")))
	if weapon.is_empty() or _adjacent_enemy_at(state, unit, cell):
		return false
	var weapon_range: int = int(weapon.get("range", 0))
	for target in opponents(state, unit):
		var target_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
		if CombatCore.grid_distance(cell, target_cell) > weapon_range:
			continue
		if CombatCore.has_los(state, cell, target_cell):
			return true
	return false


static func _can_melee_from(
	state: Dictionary,
	unit: Dictionary,
	cell: Vector2i,
	remaining_ap: int
) -> bool:
	if remaining_ap < CombatCore.MELEE_AP_COST:
		return false
	if CombatCore.weapon_def(state, String(unit.get("weapon_id", ""))).is_empty():
		return false
	return _adjacent_enemy_at(state, unit, cell)


static func _adjacent_enemy_at(state: Dictionary, unit: Dictionary, cell: Vector2i) -> bool:
	for target in opponents(state, unit):
		var target_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
		if CombatCore.grid_distance(cell, target_cell) == CombatCore.MELEE_RANGE:
			return true
	return false


## Живые враги в детерминированном порядке очереди хода (игрок первым, враги по id).
static func opponents(state: Dictionary, unit: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var team: String = String(unit.get("team", ""))
	var unit_id: String = String(unit.get("id", ""))
	for other_id in CombatCore.turn_order(state):
		if other_id == unit_id:
			continue
		var other: Dictionary = CombatCore.get_unit(state, other_id)
		if other.is_empty() or int(other.get("hp", 0)) <= 0:
			continue
		if String(other.get("team", "")) == team:
			continue
		result.append(other)
	return result


static func adjacent_targets(state: Dictionary, unit: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var unit_cell: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	for target in opponents(state, unit):
		var target_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
		if CombatCore.grid_distance(unit_cell, target_cell) == CombatCore.MELEE_RANGE:
			result.append(target)
	return result
