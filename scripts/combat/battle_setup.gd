extends RefCounted
## Загрузка данных боевой сцены T-014: каталог оружия/перков, снаряжение пресета,
## юниты и препятствия. Правила — в CombatState/CharacterRules; здесь только адаптер данных.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")

const BATTLE_DATA_PATH := "res://data/battles/battle_demo.json"
const WEAPONS_DIR := "res://data/weapons"
const PERKS_DIR := "res://data/perks"
const PRESETS_PATH := "res://data/characters/presets.json"
const PLAYER_UNIT_ID := "player"
const FALLBACK_PLAYER_CELL := Vector2i(4, 5)
const FALLBACK_WEAPON_ID := "wpn_pistol"


## Собрать состояние боя из данных сцены, клеток препятствий доски и актора Game.state.
static func build_state(
	battle_data: Dictionary,
	obstacle_cells: Array,
	actor: Dictionary
) -> Dictionary:
	var catalog: Dictionary = load_catalog()
	var units: Array = [build_player_unit(battle_data, actor, catalog)]
	units.append_array(build_enemy_units(battle_data))
	var obstacles: Array = build_obstacles(
		obstacle_cells, battle_data.get("cover_overrides", [])
	)
	return CombatCore.create_state(units, obstacles, catalog)


## Каталог боя: все data/weapons/*.json и data/perks/*.json, по id.
static func load_catalog() -> Dictionary:
	var weapons: Dictionary = {}
	var weapons_dir: DirAccess = DirAccess.open(WEAPONS_DIR)
	if weapons_dir != null:
		var files: PackedStringArray = weapons_dir.get_files()
		files.sort()
		for file_name in files:
			if not file_name.ends_with(".json"):
				continue
			var weapon: Dictionary = _load_json("%s/%s" % [WEAPONS_DIR, file_name])
			var weapon_id: String = String(weapon.get("id", file_name.get_basename()))
			if not weapon.is_empty() and not weapon_id.is_empty():
				weapons[weapon_id] = weapon
	var perks: Dictionary = {}
	var perks_dir: DirAccess = DirAccess.open(PERKS_DIR)
	if perks_dir != null:
		var perk_files: PackedStringArray = perks_dir.get_files()
		perk_files.sort()
		for file_name in perk_files:
			if not file_name.ends_with(".json"):
				continue
			var perk: Dictionary = _load_json("%s/%s" % [PERKS_DIR, file_name])
			var perk_id: String = String(perk.get("id", file_name.get_basename()))
			if not perk.is_empty() and not perk_id.is_empty():
				perks[perk_id] = perk
	return {"weapons": weapons, "perks": perks}


static func load_battle_data() -> Dictionary:
	var data: Dictionary = _load_json(BATTLE_DATA_PATH)
	if data.is_empty():
		push_warning("Battle data not found or invalid: %s" % BATTLE_DATA_PATH)
	return data


## Препятствия боя: все клетки объектов доски (по умолчанию full) + cover_overrides.
static func build_obstacles(obstacle_cells: Array, overrides_value: Variant) -> Array:
	var overrides: Dictionary = {}
	if overrides_value is Array:
		for value in (overrides_value as Array):
			if not (value is Dictionary):
				continue
			var override: Dictionary = value
			var cell: Vector2i = _cell_from_data(override.get("cell", null))
			var cover: String = String(override.get("cover", ""))
			if GridCore.in_bounds(cell) and CombatCore.COVERS.has(cover):
				overrides[cell] = cover
	var result: Array = []
	for cell_value in obstacle_cells:
		if not (cell_value is Vector2i):
			continue
		var cell: Vector2i = cell_value
		if not GridCore.in_bounds(cell):
			continue
		var cover: String = String(overrides.get(cell, CombatCore.COVER_FULL))
		result.append({"cell": cell, "cover": cover})
	return result


static func build_player_unit(
	battle_data: Dictionary,
	actor: Dictionary,
	catalog: Dictionary
) -> Dictionary:
	var attributes: Dictionary = _dict_field(actor, "attributes")
	var skills: Dictionary = _dict_field(actor, "skills")
	var perks: Array = _array_field(actor, "perks")
	var base_hp: int = maxi(1, int(battle_data.get("player_base_hp", 14)))
	var perk_defs: Dictionary = catalog.get("perks", {})
	var max_hp: int = CharacterCore.max_hp(base_hp, actor, perk_defs)
	var cell: Vector2i = _cell_from_data(battle_data.get("player_cell", null))
	if not GridCore.in_bounds(cell):
		cell = FALLBACK_PLAYER_CELL
	var equipment: Dictionary = _player_equipment(battle_data, actor)
	return {
		"id": PLAYER_UNIT_ID,
		"team": CombatCore.TEAM_PLAYER,
		"cell": cell,
		"hp": max_hp,
		"max_hp": max_hp,
		"attributes": attributes,
		"skills": skills,
		"perks": perks,
		"weapon_id": String(equipment.get("weapon_id", FALLBACK_WEAPON_ID)),
		"grenades": int(equipment.get("grenades", 0)),
	}


static func build_enemy_units(battle_data: Dictionary) -> Array:
	var units: Array = []
	var enemies_value: Variant = battle_data.get("enemies", [])
	if not (enemies_value is Array):
		return units
	var default_weapon: String = String(battle_data.get("enemy_weapon", ""))
	for enemy_value in (enemies_value as Array):
		if not (enemy_value is Dictionary):
			continue
		var enemy: Dictionary = enemy_value
		var enemy_id: String = String(enemy.get("id", ""))
		var enemy_cell: Vector2i = _cell_from_data(enemy.get("cell", null))
		if enemy_id.is_empty() or not GridCore.in_bounds(enemy_cell):
			continue
		var max_hp: int = maxi(1, int(enemy.get("max_hp", 1)))
		var weapon_id: String = String(enemy.get("weapon_id", default_weapon))
		units.append({
			"id": enemy_id,
			"team": CombatCore.TEAM_ENEMY,
			"cell": enemy_cell,
			"hp": max_hp,
			"max_hp": max_hp,
			"attributes": _dict_field(enemy, "attributes"),
			"skills": _dict_field(enemy, "skills"),
			"perks": _array_field(enemy, "perks"),
			"weapon_id": weapon_id,
			"grenades": maxi(0, int(enemy.get("grenades", 0))),
		})
	return units


## Снаряжение игрока: пресет из presets.json, иначе значения по умолчанию из данных боя.
static func _player_equipment(battle_data: Dictionary, actor: Dictionary) -> Dictionary:
	var weapon_id: String = String(battle_data.get("player_weapon", FALLBACK_WEAPON_ID))
	var grenades: int = maxi(0, int(battle_data.get("player_grenades", 0)))
	var preset_id: String = String(actor.get("preset", ""))
	if preset_id.is_empty():
		return {"weapon_id": weapon_id, "grenades": grenades}
	var presets: Dictionary = _load_json(PRESETS_PATH)
	var preset_value: Variant = presets.get(preset_id, {})
	if not (preset_value is Dictionary):
		return {"weapon_id": weapon_id, "grenades": grenades}
	var equipment_value: Variant = (preset_value as Dictionary).get("equipment", {})
	if not (equipment_value is Dictionary) or (equipment_value as Dictionary).is_empty():
		return {"weapon_id": weapon_id, "grenades": grenades}
	var equipment: Dictionary = equipment_value
	grenades = 0
	var found_weapon: bool = false
	var item_ids: Array = equipment.keys()
	item_ids.sort()
	for item_value in item_ids:
		var item_id: String = String(item_value)
		var count: int = int(equipment[item_value])
		if count <= 0:
			continue
		if item_id.begins_with("wpn_") and not found_weapon:
			weapon_id = item_id
			found_weapon = true
		elif item_id == "item_grenade":
			grenades = count
	return {"weapon_id": weapon_id, "grenades": grenades}


static func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


static func _dict_field(source: Dictionary, key: String) -> Dictionary:
	var value: Variant = source.get(key, {})
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	return {}


static func _array_field(source: Dictionary, key: String) -> Array:
	var value: Variant = source.get(key, [])
	if value is Array:
		return (value as Array).duplicate()
	return []


static func _cell_from_data(value: Variant) -> Vector2i:
	if value is Vector2i:
		return value
	if not (value is Array):
		return GridCore.INVALID_CELL
	var coords: Array = value
	if coords.size() != 2:
		return GridCore.INVALID_CELL
	var x_value: Variant = coords[0]
	var y_value: Variant = coords[1]
	if not ((x_value is int or x_value is float) and (y_value is int or y_value is float)):
		return GridCore.INVALID_CELL
	return Vector2i(int(x_value), int(y_value))
