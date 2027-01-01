extends RefCounted
## Форматирование боевых данных для UI по ключам локализации (T-014).
## Никаких правил/формул: только чтение состояния, прогноза и записей журнала.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const DialogueCore := preload("res://scripts/core/dialogue_rules.gd")


## Имя юнита для журнала/очереди: игрок или враг с id.
static func unit_name(state: Dictionary, unit_id: String) -> String:
	var unit: Dictionary = CombatCore.get_unit(state, unit_id)
	if unit.is_empty():
		return unit_id
	if String(unit.get("team", "")) == CombatCore.TEAM_PLAYER:
		return Loc.t(&"ui.battle.unit.player")
	var id: String = String(unit.get("id", ""))
	if id.is_empty():
		return Loc.t(&"ui.battle.unit.enemy")
	return Loc.t(&"ui.battle.unit.enemy_id", [id])


## Имя активного юнита для строки статуса (игрок/враг без id — как в T-008).
static func status_unit_name(unit: Dictionary) -> String:
	if String(unit.get("team", "")) == CombatCore.TEAM_PLAYER:
		return Loc.t(&"ui.battle.unit.player")
	return Loc.t(&"ui.battle.unit.enemy")


static func weapon_name(state: Dictionary, unit: Dictionary) -> String:
	var weapon_id: String = String(unit.get("weapon_id", ""))
	if weapon_id.is_empty() or CombatCore.weapon_def(state, weapon_id).is_empty():
		return Loc.t(&"ui.battle.weapon.none")
	var key: StringName = StringName("item.%s.name" % weapon_id)
	var translated: String = Loc.t(key)
	if translated == String(key):
		return weapon_id
	return translated


static func jam_name(unit: Dictionary) -> String:
	if bool(unit.get("jammed_until_end", false)):
		return Loc.t(&"ui.battle.jam.jammed_until_end")
	if bool(unit.get("jammed", false)):
		return Loc.t(&"ui.battle.jam.jammed")
	return Loc.t(&"ui.battle.jam.ready")


static func stat_name(stat_id: String) -> String:
	if stat_id.is_empty():
		return ""
	if CharacterCore.SKILLS.has(stat_id):
		return Loc.t(StringName("ui.skill.%s" % stat_id))
	if CharacterCore.ATTRIBUTES.has(stat_id):
		return Loc.t(StringName("ui.attribute.%s" % stat_id))
	return stat_id


static func outcome_text(outcome: int) -> String:
	return Loc.t(StringName("check.outcome.%s" % DialogueCore.outcome_name(outcome)))


static func action_name(action: String) -> String:
	match action:
		"move":
			return Loc.t(&"ui.battle.action.move")
		"attack", "shot", "melee":
			return Loc.t(&"ui.battle.action.attack")
		"aimed", "aimed_shot":
			return Loc.t(&"ui.battle.action.aimed")
		"push":
			return Loc.t(&"ui.battle.action.push")
		"grenade":
			return Loc.t(&"ui.battle.action.grenade")
		"repair", "repair_jam":
			return Loc.t(&"ui.battle.action.repair")
	return action


## Текст панели прогноза (показатель, сложность, шансы, эффект).
static func format_forecast(state: Dictionary, forecast: Dictionary) -> String:
	if forecast.is_empty():
		return Loc.t(&"ui.battle.forecast.none")
	var lines: PackedStringArray = PackedStringArray()
	var action: String = String(forecast.get("action", ""))
	var heading: String = action_name(action)
	if not heading.is_empty():
		lines.append(Loc.t(&"ui.battle.forecast.heading", [heading]))
	if forecast.has("primary"):
		var primary_name: String = stat_name(String(forecast.get("primary", "")))
		var secondary_name: String = stat_name(String(forecast.get("secondary", "")))
		if secondary_name.is_empty():
			lines.append(Loc.t(&"ui.battle.forecast.skill", [primary_name]))
		else:
			lines.append(Loc.t(&"ui.battle.forecast.skill_pair", [primary_name, secondary_name]))
		lines.append(Loc.t(&"ui.battle.forecast.difficulty", [
			int(forecast.get("difficulty", 0))
		]))
		lines.append(Loc.t(&"ui.battle.forecast.modifier", [
			int(forecast.get("modifier", 0))
		]))
		lines.append(Loc.t(&"ui.battle.forecast.chances", [
			int(forecast.get("success_percent", 0)),
			int(forecast.get("critical_success_percent", 0)),
			int(forecast.get("critical_failure_percent", 0)),
		]))
		lines.append(Loc.t(&"ui.battle.forecast.ap", [
			int(forecast.get("ap_cost", 0))
		]))
	if forecast.has("damage_success"):
		lines.append(Loc.t(&"ui.battle.forecast.damage", [
			int(forecast.get("damage_success", 0)),
			int(forecast.get("damage_crit", 0)),
		]))
	if bool(forecast.get("jams_on_critical_failure", false)):
		lines.append(Loc.t(&"ui.battle.forecast.crit_fail_jam"))
	if forecast.has("full_damage"):
		var scatter_value: Variant = forecast.get("scatter_cells", [])
		var scatter_count: int = 0
		if scatter_value is Array:
			scatter_count = (scatter_value as Array).size()
		lines.append(Loc.t(&"ui.battle.forecast.grenade", [
			int(forecast.get("full_damage", 0)),
			int(forecast.get("half_damage", 0)),
			scatter_count,
		]))
	if action == "repair_jam":
		lines.append(Loc.t(&"ui.battle.forecast.repair"))
	if forecast.has("from_cell") and forecast.has("to_cell"):
		var from_value: Variant = forecast.get("from_cell", null)
		var to_value: Variant = forecast.get("to_cell", null)
		if from_value is Vector2i and to_value is Vector2i:
			var from_cell: Vector2i = from_value
			var to_cell: Vector2i = to_value
			lines.append(Loc.t(&"ui.battle.forecast.push", [
				from_cell.x, from_cell.y, to_cell.x, to_cell.y,
			]))
	if action == "move":
		var path_value: Variant = forecast.get("path", [])
		var path_count: int = 0
		if path_value is Array:
			path_count = (path_value as Array).size()
		lines.append(Loc.t(&"ui.battle.forecast.move", [
			int(forecast.get("ap_cost", 0)), path_count,
		]))
		var escapes_value: Variant = forecast.get("escapes", [])
		if escapes_value is Array:
			for escape_value in (escapes_value as Array):
				if not (escape_value is Dictionary):
					continue
				var escape: Dictionary = escape_value
				var attacker_name: String = unit_name(
					state, String(escape.get("attacker_id", ""))
				)
				lines.append(Loc.t(&"ui.battle.forecast.escape", [
					attacker_name,
					int(escape.get("success_percent", 0)),
					int(escape.get("damage", 0)),
				]))
	return "\n".join(lines)


static func format_log(state: Dictionary, entries: Array) -> String:
	if entries.is_empty():
		return Loc.t(&"ui.battle.log.empty")
	var lines: PackedStringArray = PackedStringArray()
	for entry_value in entries:
		if not (entry_value is Dictionary):
			continue
		var line: String = format_log_entry(state, entry_value)
		if not line.is_empty():
			lines.append(line)
	if lines.is_empty():
		return Loc.t(&"ui.battle.log.empty")
	return "\n".join(lines)


static func format_log_entry(state: Dictionary, entry: Dictionary) -> String:
	var type: String = String(entry.get("type", ""))
	var die: int = int(entry.get("die", 0))
	var difficulty: int = int(entry.get("difficulty", 0))
	var outcome_label: String = ""
	if entry.has("outcome"):
		outcome_label = outcome_text(int(entry.get("outcome", 0)))
	var damage: int = int(entry.get("damage", 0))
	match type:
		"move":
			return Loc.t(&"ui.battle.log.move", [
				unit_name(state, String(entry.get("unit_id", ""))),
			])
		"end_turn":
			return Loc.t(&"ui.battle.log.end_turn", [
				unit_name(state, String(entry.get("from_unit_id", ""))),
				unit_name(state, String(entry.get("to_unit_id", ""))),
			])
		"shot":
			var attacker_name: String = unit_name(state, String(entry.get("attacker_id", "")))
			var target_name: String = unit_name(state, String(entry.get("target_id", "")))
			var aimed: bool = bool(entry.get("aimed", false))
			var jammed: bool = bool(entry.get("jammed", false))
			if aimed and jammed:
				return Loc.t(&"ui.battle.log.aimed_shot_jammed", [
					attacker_name, target_name, die, difficulty, outcome_label, damage,
				])
			if aimed:
				return Loc.t(&"ui.battle.log.aimed_shot", [
					attacker_name, target_name, die, difficulty, outcome_label, damage,
				])
			if jammed:
				return Loc.t(&"ui.battle.log.shot_jammed", [
					attacker_name, target_name, die, difficulty, outcome_label, damage,
				])
			return Loc.t(&"ui.battle.log.shot", [
				attacker_name, target_name, die, difficulty, outcome_label, damage,
			])
		"melee":
			return Loc.t(&"ui.battle.log.melee", [
				unit_name(state, String(entry.get("attacker_id", ""))),
				unit_name(state, String(entry.get("target_id", ""))),
				die, difficulty, outcome_label, damage,
			])
		"push":
			var pusher_name: String = unit_name(state, String(entry.get("attacker_id", "")))
			var pushed_name: String = unit_name(state, String(entry.get("target_id", "")))
			if bool(entry.get("success", false)):
				return Loc.t(&"ui.battle.log.push_success", [
					pusher_name, pushed_name, die, difficulty, outcome_label,
				])
			return Loc.t(&"ui.battle.log.push_fail", [
				pusher_name, pushed_name, die, difficulty, outcome_label,
			])
		"auto_attack":
			var attacker_name: String = unit_name(state, String(entry.get("attacker_id", "")))
			var target_name: String = unit_name(state, String(entry.get("target_id", "")))
			if bool(entry.get("dodged", false)):
				return Loc.t(&"ui.battle.log.auto_attack_dodged", [
					attacker_name, target_name, die, difficulty, outcome_label,
				])
			return Loc.t(&"ui.battle.log.auto_attack_hit", [
				attacker_name, target_name, die, difficulty, outcome_label, damage,
			])
		"repair_jam":
			var unit_label: String = unit_name(state, String(entry.get("unit_id", "")))
			if bool(entry.get("jammed_until_end", false)):
				return Loc.t(&"ui.battle.log.repair_jammed", [
					unit_label, die, difficulty, outcome_label,
				])
			if bool(entry.get("repaired", false)):
				if int(entry.get("ap_restored", 0)) > 0:
					return Loc.t(&"ui.battle.log.repair_repaired_crit", [
						unit_label, die, difficulty, outcome_label,
					])
				return Loc.t(&"ui.battle.log.repair_repaired", [
					unit_label, die, difficulty, outcome_label,
				])
			return Loc.t(&"ui.battle.log.repair_failed", [
				unit_label, die, difficulty, outcome_label,
			])
		"grenade":
			var thrower_name: String = unit_name(state, String(entry.get("attacker_id", "")))
			if bool(entry.get("scattered", false)):
				return Loc.t(&"ui.battle.log.grenade_scattered", [
					thrower_name, die, difficulty, outcome_label, damage,
				])
			return Loc.t(&"ui.battle.log.grenade", [
				thrower_name, die, difficulty, outcome_label, damage,
			])
	return ""
