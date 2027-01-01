class_name CombatAI
extends RefCounted
## Чистый детерминированный ИИ противников (T-013): один ход активного врага.
## Оценка целей/укрытий/LOS, движения, гранат — в CombatAIPlanner; правила и проверки —
## только в CombatState. Затем ход завершается через CombatState.end_turn.
## Глобальный RNG не используется, разброс гранаты идёт через переданный rng.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const Planner := preload("res://scripts/core/combat_ai_planner.gd")

const MAX_ACTIONS: int = 8


## Ход активного врага unit_id: детерминированный выбор действий в пределах AP,
## затем end_turn (если бой продолжается и ход всё ещё у этого юнита).
## Недопустимый вызов (не активный живой враг, терминальный статус) — равная копия.
## Без валидного check_fn ИИ не действует и просто завершает ход; без rng не бросает гранаты.
static func take_turn(
	state: Dictionary,
	unit_id: String,
	check_fn: Callable = Callable(),
	rng: RandomNumberGenerator = null
) -> Dictionary:
	var next: Dictionary = state.duplicate(true)
	if not _is_active_enemy(next, unit_id):
		return next
	var steps: int = 0
	while steps < MAX_ACTIONS and _is_active_enemy(next, unit_id):
		var action: Dictionary = _choose_action(next, unit_id, check_fn, rng)
		if action.is_empty():
			break
		var updated: Dictionary = _apply_action(next, unit_id, action, check_fn, rng)
		if updated == next:
			break
		next = updated
		steps += 1
	if _is_active_enemy(next, unit_id):
		next = CombatCore.end_turn(next)
	return next


static func _is_active_enemy(state: Dictionary, unit_id: String) -> bool:
	if String(state.get("status", "")) != CombatCore.STATUS_ONGOING:
		return false
	if unit_id.is_empty() or CombatCore.active_unit_id(state) != unit_id:
		return false
	var unit: Dictionary = CombatCore.get_unit(state, unit_id)
	if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
		return false
	return String(unit.get("team", "")) == CombatCore.TEAM_ENEMY


static func _choose_action(
	state: Dictionary,
	unit_id: String,
	check_fn: Callable,
	rng: RandomNumberGenerator
) -> Dictionary:
	if not check_fn.is_valid():
		return {}
	var unit: Dictionary = CombatCore.get_unit(state, unit_id)
	if unit.is_empty() or int(unit.get("ap", 0)) <= 0:
		return {}
	var weapon: Dictionary = CombatCore.weapon_def(state, String(unit.get("weapon_id", "")))
	if CombatCore.is_engaged(state, unit_id):
		var contact_action: Dictionary = _choose_contact_action(state, unit_id, unit, weapon)
		if not contact_action.is_empty():
			return contact_action
		var engaged_grenade: Vector2i = Planner.best_grenade_target(state, unit_id, unit, rng)
		if engaged_grenade != GridCore.INVALID_CELL:
			return {"type": "grenade", "target_cell": engaged_grenade}
		if _can_repair(unit):
			return {"type": "repair_jam"}
	else:
		var shoot_id: String = Planner.best_shoot_target(state, unit_id)
		if not shoot_id.is_empty() and Planner.can_kill_with_shot(state, weapon, shoot_id):
			return {"type": "shot", "target_id": shoot_id}
		var grenade_cell: Vector2i = Planner.best_grenade_target(state, unit_id, unit, rng)
		if grenade_cell != GridCore.INVALID_CELL:
			return {"type": "grenade", "target_cell": grenade_cell}
		if not shoot_id.is_empty():
			return {"type": "shot", "target_id": shoot_id}
		if _can_repair(unit):
			return {"type": "repair_jam"}
	var move_cell: Vector2i = Planner.best_move(state, unit_id, unit)
	if move_cell != GridCore.INVALID_CELL:
		return {"type": "move", "cell": move_cell}
	return {}


## Действия в контакте: толчок ради выстрела (если стрельба профильнее),
## иначе ближний бой; без оружия — толчок. Провал толчка оставляет AP на ближний бой.
static func _choose_contact_action(
	state: Dictionary,
	unit_id: String,
	unit: Dictionary,
	weapon: Dictionary
) -> Dictionary:
	var adjacent: Array[Dictionary] = Planner.adjacent_targets(state, unit)
	if adjacent.is_empty():
		return {}
	var ap: int = int(unit.get("ap", 0))
	if ap >= CombatCore.PUSH_AP_COST + CombatCore.SHOT_AP_COST:
		var push_target: Dictionary = _push_then_shoot_target(state, unit_id, unit, weapon, adjacent)
		if not push_target.is_empty():
			return {"type": "push", "target_id": String(push_target.get("id", ""))}
	if not weapon.is_empty() and ap >= CombatCore.MELEE_AP_COST:
		return {"type": "melee", "target_id": String(_pick_adjacent_target(adjacent).get("id", ""))}
	if ap >= CombatCore.PUSH_AP_COST:
		for target in adjacent:
			var target_id: String = String(target.get("id", ""))
			if CombatCore.can_push(state, unit_id, target_id):
				return {"type": "push", "target_id": target_id}
	return {}


## Цель для толчка с последующим выстрелом: один соседний враг, оружие не заклинено,
## firearms выше melee, после успешного толчка цель в дальности и LOS, соседей нет.
static func _push_then_shoot_target(
	state: Dictionary,
	unit_id: String,
	unit: Dictionary,
	weapon: Dictionary,
	adjacent: Array[Dictionary]
) -> Dictionary:
	if adjacent.size() != 1 or weapon.is_empty() or bool(unit.get("jammed", false)):
		return {}
	if CharacterCore.actor_value(unit, &"firearms") <= CharacterCore.actor_value(unit, &"melee"):
		return {}
	var target: Dictionary = adjacent[0]
	var target_id: String = String(target.get("id", ""))
	if not CombatCore.can_push(state, unit_id, target_id):
		return {}
	var from_cell: Vector2i = unit.get("cell", GridCore.INVALID_CELL)
	var target_cell: Vector2i = target.get("cell", GridCore.INVALID_CELL)
	var pushed_cell: Vector2i = target_cell + (target_cell - from_cell)
	if not GridCore.in_bounds(pushed_cell) or CombatCore.is_cell_blocked(state, pushed_cell):
		return {}
	if CombatCore.grid_distance(from_cell, pushed_cell) > int(weapon.get("range", 0)):
		return {}
	if not CombatCore.has_los(state, from_cell, pushed_cell):
		return {}
	return target


static func _pick_adjacent_target(adjacent: Array[Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var best_hp: int = 1000000
	for target in adjacent:
		var hp: int = int(target.get("hp", 0))
		if best.is_empty() or hp < best_hp:
			best = target
			best_hp = hp
	return best


static func _can_repair(unit: Dictionary) -> bool:
	if not bool(unit.get("jammed", false)) or bool(unit.get("jammed_until_end", false)):
		return false
	return int(unit.get("ap", 0)) >= CombatCore.JAM_REPAIR_AP_COST


static func _apply_action(
	state: Dictionary,
	unit_id: String,
	action: Dictionary,
	check_fn: Callable,
	rng: RandomNumberGenerator
) -> Dictionary:
	match String(action.get("type", "")):
		"shot":
			return CombatCore.resolve_shot(
				state, unit_id, String(action.get("target_id", "")), false, check_fn
			)
		"melee":
			return CombatCore.resolve_melee(
				state, unit_id, String(action.get("target_id", "")), check_fn
			)
		"push":
			return CombatCore.resolve_push(
				state, unit_id, String(action.get("target_id", "")), check_fn
			)
		"grenade":
			var target_cell: Vector2i = action.get("target_cell", GridCore.INVALID_CELL)
			return CombatCore.resolve_grenade(state, unit_id, target_cell, check_fn, rng)
		"repair_jam":
			return CombatCore.repair_jam(state, unit_id, check_fn)
		"move":
			var cell: Vector2i = action.get("cell", GridCore.INVALID_CELL)
			return CombatCore.move_unit(state, unit_id, cell, check_fn)
	return state.duplicate(true)
