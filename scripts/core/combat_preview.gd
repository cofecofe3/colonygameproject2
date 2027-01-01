class_name CombatPreview
extends RefCounted
## Чистый прогноз боя и данные подсветки для UI (T-014).
## Считает те же проверки, что Game.check/CombatState (через CharacterRules и SkillCheck),
## без RNG, без вызова check_fn и без изменения состояния. Формулы не дублируются:
## доступность и параметры действий берутся из публичных функций CombatState.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const SkillCore := preload("res://scripts/core/skill_check.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")


## Прогноз обычного/прицельного выстрела по цели или {} (действие недоступно).
static func forecast_shot(
	state: Dictionary,
	attacker_id: String,
	target_id: String,
	aimed: bool = false
) -> Dictionary:
	var plan: Dictionary = CombatCore.shot_plan(state, attacker_id, target_id, aimed)
	if plan.is_empty():
		return {}
	var attacker: Dictionary = plan["attacker"]
	var weapon: Dictionary = plan["weapon"]
	var actor: Dictionary = CombatCore.actor_for(attacker)
	var difficulty: int = int(plan["difficulty"])
	var extra_modifier: int = CombatCore.AIMED_MODIFIER if aimed else 0
	var result: Dictionary = _check_fields(
		actor,
		&"firearms",
		&"",
		difficulty,
		extra_modifier,
		CombatCore.perk_defs(state)
	)
	var base_damage: int = int(weapon.get("damage", 0))
	if aimed:
		base_damage += CombatCore.AIMED_DAMAGE_BONUS
	result["action"] = "aimed_shot" if aimed else "shot"
	result["attacker_id"] = attacker_id
	result["target_id"] = target_id
	result["ap_cost"] = int(plan["ap_cost"])
	result["weapon_id"] = String(weapon.get("id", ""))
	result["aimed"] = aimed
	result["cover_bonus"] = int(plan["cover_bonus"])
	result["base_damage"] = base_damage
	result["damage_success"] = CombatCore.outcome_damage(SkillCore.Outcome.SUCCESS, base_damage)
	result["damage_crit"] = CombatCore.outcome_damage(
		SkillCore.Outcome.CRITICAL_SUCCESS, base_damage
	)
	result["jams_on_critical_failure"] = int(result.get("critical_failure_count", 0)) > 0
	return result


## Прогноз ближнего боя по цели или {}.
static func forecast_melee(state: Dictionary, attacker_id: String, target_id: String) -> Dictionary:
	var plan: Dictionary = CombatCore.melee_plan(state, attacker_id, target_id)
	if plan.is_empty():
		return {}
	var attacker: Dictionary = plan["attacker"]
	var weapon: Dictionary = plan["weapon"]
	var actor: Dictionary = CombatCore.actor_for(attacker)
	var perk_defs: Dictionary = CombatCore.perk_defs(state)
	var difficulty: int = int(plan["difficulty"])
	var result: Dictionary = _check_fields(
		actor, &"melee", &"", difficulty, 0, perk_defs
	)
	var base_damage: int = CharacterCore.melee_damage(
		int(weapon.get("damage", 0)), actor, perk_defs
	)
	result["action"] = "melee"
	result["attacker_id"] = attacker_id
	result["target_id"] = target_id
	result["ap_cost"] = int(plan["ap_cost"])
	result["weapon_id"] = String(weapon.get("id", ""))
	result["base_damage"] = base_damage
	result["damage_success"] = CombatCore.outcome_damage(SkillCore.Outcome.SUCCESS, base_damage)
	result["damage_crit"] = CombatCore.outcome_damage(
		SkillCore.Outcome.CRITICAL_SUCCESS, base_damage
	)
	result["jams_on_critical_failure"] = false
	return result


## «Атака» без выбора вида: в контакте — ближний бой, иначе обычный выстрел.
static func forecast_attack(state: Dictionary, attacker_id: String, target_id: String) -> Dictionary:
	var melee_plan: Dictionary = CombatCore.melee_plan(state, attacker_id, target_id)
	if not melee_plan.is_empty():
		return forecast_melee(state, attacker_id, target_id)
	return forecast_shot(state, attacker_id, target_id, false)


## Прогноз толчка по цели или {}.
static func forecast_push(state: Dictionary, unit_id: String, target_id: String) -> Dictionary:
	var plan: Dictionary = CombatCore.push_plan(state, unit_id, target_id)
	if plan.is_empty():
		return {}
	var pusher: Dictionary = CombatCore.get_unit(state, unit_id)
	var target: Dictionary = CombatCore.get_unit(state, target_id)
	var pusher_actor: Dictionary = CombatCore.actor_for(pusher)
	var target_actor: Dictionary = CombatCore.actor_for(target)
	var difficulty: int = CombatCore.opposed_difficulty(
		state,
		pusher_actor,
		target_actor,
		&"strength",
		CombatCore.PUSH_BASE_DIFFICULTY
	)
	var result: Dictionary = _check_fields(
		pusher_actor, &"strength", &"", difficulty, 0, CombatCore.perk_defs(state)
	)
	result["action"] = "push"
	result["attacker_id"] = unit_id
	result["target_id"] = target_id
	result["ap_cost"] = CombatCore.PUSH_AP_COST
	result["from_cell"] = plan["from"]
	result["to_cell"] = plan["to"]
	return result


## Прогноз броска гранаты в клетку или {}.
static func forecast_grenade(state: Dictionary, unit_id: String, target_cell: Vector2i) -> Dictionary:
	if not CombatCore.can_throw_grenade(state, unit_id, target_cell):
		return {}
	var thrower: Dictionary = CombatCore.get_unit(state, unit_id)
	var actor: Dictionary = CombatCore.actor_for(thrower)
	var result: Dictionary = _check_fields(
		actor,
		&"throwing",
		&"explosives",
		CombatCore.GRENADE_DIFFICULTY,
		0,
		CombatCore.perk_defs(state)
	)
	var full_damage: int = CombatCore.grenade_full_damage(actor)
	result["action"] = "grenade"
	result["attacker_id"] = unit_id
	result["ap_cost"] = CombatCore.GRENADE_AP_COST
	result["target_cell"] = target_cell
	result["blast_cells"] = CombatCore.grenade_blast_cells(target_cell)
	result["scatter_cells"] = CombatCore.grenade_scatter_cells(state, target_cell)
	result["full_damage"] = full_damage
	result["half_damage"] = CombatCore.grenade_half_damage(full_damage)
	return result


## Прогноз починки клина или {}.
static func forecast_repair_jam(state: Dictionary, unit_id: String) -> Dictionary:
	if not CombatCore.can_repair_jam(state, unit_id):
		return {}
	var unit: Dictionary = CombatCore.get_unit(state, unit_id)
	var actor: Dictionary = CombatCore.actor_for(unit)
	var result: Dictionary = _check_fields(
		actor,
		&"mechanics",
		&"firearms",
		CombatCore.JAM_REPAIR_DIFFICULTY,
		0,
		CombatCore.perk_defs(state)
	)
	result["action"] = "repair_jam"
	result["attacker_id"] = unit_id
	result["ap_cost"] = CombatCore.JAM_REPAIR_AP_COST
	return result


## Прогноз перемещения: путь, стоимость и автоатаки при выходе из контакта.
static func forecast_move(state: Dictionary, unit_id: String, target_cell: Vector2i) -> Dictionary:
	if not CombatCore.can_move_to(state, unit_id, target_cell):
		return {}
	var path: Array[Vector2i] = CombatCore.movement_path(state, unit_id, target_cell)
	if path.is_empty():
		return {}
	var mover: Dictionary = CombatCore.get_unit(state, unit_id)
	var mover_actor: Dictionary = CombatCore.actor_for(mover)
	var perk_defs: Dictionary = CombatCore.perk_defs(state)
	var escapes: Array[Dictionary] = []
	for attacker in CombatCore.auto_attackers_for_move(state, unit_id, target_cell):
		var attacker_id: String = String(attacker.get("id", ""))
		var attacker_actor: Dictionary = CombatCore.actor_for(attacker)
		var weapon: Dictionary = CombatCore.weapon_def(state, String(attacker.get("weapon_id", "")))
		if weapon.is_empty():
			continue
		var difficulty: int = CombatCore.opposed_difficulty(
			state,
			mover_actor,
			attacker_actor,
			&"agility",
			CombatCore.DODGE_BASE_DIFFICULTY
		)
		var escape: Dictionary = _check_fields(
			mover_actor, &"agility", &"", difficulty, 0, perk_defs
		)
		escape["action"] = "escape"
		escape["attacker_id"] = attacker_id
		escape["damage"] = CombatCore.auto_attack_damage(
			int(weapon.get("damage", 0)), attacker_actor, perk_defs
		)
		escapes.append(escape)
	return {
		"action": "move",
		"attacker_id": unit_id,
		"target_cell": target_cell,
		"ap_cost": CombatCore.MOVE_COST,
		"path": path,
		"escapes": escapes,
	}


## Прогноз действия по режиму панели и клетке ("" — без цели, например починка).
static func forecast_action(
	state: Dictionary,
	unit_id: String,
	action: String,
	cell: Vector2i = GridCore.INVALID_CELL
) -> Dictionary:
	match action:
		"move":
			return forecast_move(state, unit_id, cell)
		"grenade":
			return forecast_grenade(state, unit_id, cell)
		"repair", "repair_jam":
			return forecast_repair_jam(state, unit_id)
		"attack", "aimed":
			var occupant: Dictionary = CombatCore.unit_at(state, cell)
			if occupant.is_empty():
				return {}
			var target_id: String = String(occupant.get("id", ""))
			if action == "attack":
				return forecast_attack(state, unit_id, target_id)
			return forecast_shot(state, unit_id, target_id, true)
		"push":
			var occupant: Dictionary = CombatCore.unit_at(state, cell)
			if occupant.is_empty():
				return {}
			return forecast_push(state, unit_id, String(occupant.get("id", "")))
	return {}


## Доступность действий панели для активного юнита (без бросков/RNG).
static func action_availability(state: Dictionary, unit_id: String) -> Dictionary:
	var availability: Dictionary = {
		"move": false,
		"attack": false,
		"aimed": false,
		"push": false,
		"grenade": false,
		"repair": false,
		"end_turn": false,
	}
	if String(state.get("status", "")) != CombatCore.STATUS_ONGOING:
		return availability
	if CombatCore.active_unit_id(state) != unit_id:
		return availability
	var unit: Dictionary = CombatCore.get_unit(state, unit_id)
	if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
		return availability
	availability["end_turn"] = true
	availability["move"] = not CombatCore.reachable_cells(state, unit_id).is_empty()
	availability["repair"] = CombatCore.can_repair_jam(state, unit_id)
	var unit_team: String = String(unit.get("team", ""))
	var can_attack: bool = false
	var can_aimed: bool = false
	var can_push: bool = false
	for enemy_id in CombatCore.turn_order(state):
		if enemy_id == unit_id:
			continue
		var enemy: Dictionary = CombatCore.get_unit(state, enemy_id)
		if enemy.is_empty() or String(enemy.get("team", "")) == unit_team:
			continue
		if CombatCore.can_shoot(state, unit_id, enemy_id, true):
			can_aimed = true
		if CombatCore.can_shoot(state, unit_id, enemy_id, false):
			can_attack = true
		if not CombatCore.melee_plan(state, unit_id, enemy_id).is_empty():
			can_attack = true
		if CombatCore.can_push(state, unit_id, enemy_id):
			can_push = true
	availability["attack"] = can_attack
	availability["aimed"] = can_aimed
	availability["push"] = can_push
	availability["grenade"] = _can_throw_any_grenade(state, unit_id, unit)
	return availability


## LOS и клетки укрытия для подсветки: линия до цели, укрытия цели и свои.
## Возвращает { line, los, cover_bonus, target_half, target_full, self_half, self_full }.
static func highlights(state: Dictionary, unit_id: String, target_cell: Vector2i) -> Dictionary:
	var result: Dictionary = {
		"line": [],
		"los": false,
		"cover_bonus": 0,
		"target_half": [],
		"target_full": [],
		"self_half": [],
		"self_full": [],
	}
	var unit: Dictionary = CombatCore.get_unit(state, unit_id)
	if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
		return result
	var from_value: Variant = unit.get("cell", GridCore.INVALID_CELL)
	if not (from_value is Vector2i) or not GridCore.in_bounds(from_value):
		return result
	var from_cell: Vector2i = from_value
	var self_half: Array[Vector2i] = []
	var self_full: Array[Vector2i] = []
	var seen_self_half: Dictionary = {}
	var seen_self_full: Dictionary = {}
	var unit_team: String = String(unit.get("team", ""))
	for enemy_id in CombatCore.turn_order(state):
		if enemy_id == unit_id:
			continue
		var enemy: Dictionary = CombatCore.get_unit(state, enemy_id)
		if enemy.is_empty() or String(enemy.get("team", "")) == unit_team:
			continue
		if int(enemy.get("hp", 0)) <= 0:
			continue
		var enemy_cell_value: Variant = enemy.get("cell", GridCore.INVALID_CELL)
		if not (enemy_cell_value is Vector2i) or not GridCore.in_bounds(enemy_cell_value):
			continue
		var enemy_line: Array[Vector2i] = CombatCore.line_cells(from_cell, enemy_cell_value)
		_collect_line_cover(
			state, enemy_line, self_half, self_full, seen_self_half, seen_self_full
		)
	result["self_half"] = self_half
	result["self_full"] = self_full
	if GridCore.in_bounds(target_cell):
		var line: Array[Vector2i] = CombatCore.line_cells(from_cell, target_cell)
		result["line"] = line
		result["los"] = CombatCore.has_los(state, from_cell, target_cell)
		result["cover_bonus"] = CombatCore.cover_bonus(state, from_cell, target_cell)
		var target_half: Array[Vector2i] = []
		var target_full: Array[Vector2i] = []
		_collect_line_cover(state, line, target_half, target_full, {}, {})
		result["target_half"] = target_half
		result["target_full"] = target_full
	return result


static func _check_fields(
	actor: Dictionary,
	primary: StringName,
	secondary: StringName,
	difficulty: int,
	extra_modifier: int,
	perk_defs: Dictionary
) -> Dictionary:
	var primary_value: int = CharacterCore.actor_value(actor, primary)
	var secondary_value: int = 0
	if secondary != &"":
		secondary_value = CharacterCore.actor_value(actor, secondary)
	var profile: Dictionary = CharacterCore.build_check_profile(
		actor, primary, secondary, extra_modifier, perk_defs
	)
	var result: Dictionary = SkillCore.outcome_counts(
		primary_value,
		secondary_value,
		difficulty,
		int(profile["modifier"]),
		int(profile["crit_fail_max"])
	)
	result["primary"] = String(primary)
	result["primary_value"] = primary_value
	result["secondary"] = String(secondary)
	result["secondary_value"] = secondary_value
	result["difficulty"] = difficulty
	result["extra_modifier"] = extra_modifier
	result["modifier"] = int(profile["modifier"])
	result["crit_fail_max"] = int(profile["crit_fail_max"])
	result["total_faces"] = SkillCore.DIE_SIDES
	return result


static func _can_throw_any_grenade(
	state: Dictionary,
	unit_id: String,
	unit: Dictionary
) -> bool:
	if int(unit.get("grenades", 0)) <= 0:
		return false
	if int(unit.get("ap", 0)) < CombatCore.GRENADE_AP_COST:
		return false
	for x in range(GridCore.WIDTH):
		for y in range(GridCore.HEIGHT):
			if CombatCore.can_throw_grenade(state, unit_id, Vector2i(x, y)):
				return true
	return false


static func _collect_line_cover(
	state: Dictionary,
	line: Array[Vector2i],
	half_cells: Array[Vector2i],
	full_cells: Array[Vector2i],
	seen_half: Dictionary,
	seen_full: Dictionary
) -> void:
	if line.size() < 3:
		return
	for index in range(1, line.size() - 1):
		var cell: Vector2i = line[index]
		var obstacle: Dictionary = CombatCore.obstacle_at(state, cell)
		if obstacle.is_empty():
			continue
		var cover: String = String(obstacle.get("cover", CombatCore.COVER_FULL))
		if cover == CombatCore.COVER_HALF:
			if not seen_half.has(cell):
				seen_half[cell] = true
				half_cells.append(cell)
		elif cover == CombatCore.COVER_FULL:
			if not seen_full.has(cell):
				seen_full[cell] = true
				full_cells.append(cell)
