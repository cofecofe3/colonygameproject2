extends Node2D
## Пробная боевая сцена T-008: адаптер Board ↔ CombatState.
## Правила очереди, AP, движения и победы/поражения — в CombatState (scripts/core/combat_rules.gd).
## Здесь только загрузка данных сцены, ввод и отображение состояния.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const BATTLE_DATA_PATH := "res://data/battles/battle_demo.json"
const PERKS_DIR := "res://data/perks"
const PLAYER_UNIT_ID := "player"
const FALLBACK_PLAYER_CELL := Vector2i(4, 5)

var _initialized: bool = false
var _board: Node2D
var _state: Dictionary = {}
var _status_label: Label
var _hint_label: Label
var _end_turn_button: Button
var _restart_button: Button


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_board = get_node_or_null("Board") as Node2D
	_build_ui()
	if _board != null and not _board.is_connected(&"cell_clicked", _on_board_cell_clicked):
		_board.connect(&"cell_clicked", _on_board_cell_clicked)
	if _state.is_empty():
		_state = _build_initial_state()
		_apply_state()


## Начать/перезапустить пробный бой из данных сцены и Game.state.actor.
func start_battle() -> Dictionary:
	_ensure_initialized()
	_state = _build_initial_state()
	_apply_state()
	return _state.duplicate(true)


func get_state() -> Dictionary:
	_ensure_initialized()
	return _state.duplicate(true)


func get_board() -> Node2D:
	_ensure_initialized()
	return _board


## Клик по клетке: попытка перемещения активного юнита через CombatState.
func click_cell(cell: Vector2i) -> Dictionary:
	_ensure_initialized()
	var active_id: String = CombatCore.active_unit_id(_state)
	if not CombatCore.can_move_to(_state, active_id, cell):
		return _state.duplicate(true)
	_state = CombatCore.move_unit(_state, active_id, cell, Callable(Game, "check"))
	_apply_state()
	return _state.duplicate(true)


## Конец хода (0 AP): передаёт ход следующему юниту через CombatState.
func end_turn() -> Dictionary:
	_ensure_initialized()
	_state = CombatCore.end_turn(_state)
	_apply_state()
	return _state.duplicate(true)


func _on_board_cell_clicked(cell: Vector2i) -> void:
	click_cell(cell)


func _on_end_turn_pressed() -> void:
	end_turn()


func _on_restart_pressed() -> void:
	start_battle()


func _build_initial_state() -> Dictionary:
	var data: Dictionary = _load_battle_data()
	var obstacles: Array = []
	if _board != null:
		var obstacle_cells_value: Variant = _board.call("get_obstacle_cells")
		if obstacle_cells_value is Array:
			for cell_value in obstacle_cells_value:
				if cell_value is Vector2i:
					obstacles.append({"cell": cell_value, "cover": CombatCore.COVER_FULL})
	var units: Array = [_build_player_unit(data)]
	var enemies_value: Variant = data.get("enemies", [])
	if enemies_value is Array:
		for enemy_value in enemies_value:
			if not (enemy_value is Dictionary):
				continue
			var enemy: Dictionary = enemy_value
			var enemy_id: String = String(enemy.get("id", ""))
			var enemy_cell: Vector2i = _cell_from_data(enemy.get("cell", null))
			if enemy_id.is_empty() or not GridCore.in_bounds(enemy_cell):
				continue
			var max_hp: int = maxi(1, int(enemy.get("max_hp", 1)))
			units.append({
				"id": enemy_id,
				"team": CombatCore.TEAM_ENEMY,
				"cell": enemy_cell,
				"hp": max_hp,
				"max_hp": max_hp,
				"attributes": {},
				"skills": {},
				"perks": [],
			})
	return CombatCore.create_state(units, obstacles)


func _build_player_unit(data: Dictionary) -> Dictionary:
	var actor: Dictionary = {}
	var actor_value: Variant = Game.state.get("actor", {})
	if actor_value is Dictionary:
		actor = actor_value
	var attributes: Dictionary = {}
	var attributes_value: Variant = actor.get("attributes", {})
	if attributes_value is Dictionary:
		attributes = (attributes_value as Dictionary).duplicate(true)
	var skills: Dictionary = {}
	var skills_value: Variant = actor.get("skills", {})
	if skills_value is Dictionary:
		skills = (skills_value as Dictionary).duplicate(true)
	var perks: Array = []
	var perks_value: Variant = actor.get("perks", [])
	if perks_value is Array:
		perks = (perks_value as Array).duplicate()
	var base_hp: int = maxi(1, int(data.get("player_base_hp", 14)))
	var max_hp: int = CharacterCore.max_hp(base_hp, actor, _load_perk_defs(perks))
	var cell: Vector2i = _cell_from_data(data.get("player_cell", null))
	if not GridCore.in_bounds(cell):
		cell = FALLBACK_PLAYER_CELL
	return {
		"id": PLAYER_UNIT_ID,
		"team": CombatCore.TEAM_PLAYER,
		"cell": cell,
		"hp": max_hp,
		"max_hp": max_hp,
		"attributes": attributes,
		"skills": skills,
		"perks": perks,
	}


func _load_battle_data() -> Dictionary:
	if not FileAccess.file_exists(BATTLE_DATA_PATH):
		push_warning("Battle data not found: %s" % BATTLE_DATA_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BATTLE_DATA_PATH))
	if parsed is Dictionary:
		return parsed
	push_warning("Invalid battle data: %s" % BATTLE_DATA_PATH)
	return {}


func _load_perk_defs(perks: Array) -> Dictionary:
	var defs: Dictionary = {}
	for perk_value in perks:
		var perk_id: String = String(perk_value)
		if perk_id.is_empty() or defs.has(perk_id):
			continue
		var path: String = "%s/%s.json" % [PERKS_DIR, perk_id]
		if not FileAccess.file_exists(path):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			defs[perk_id] = parsed
	return defs


func _cell_from_data(value: Variant) -> Vector2i:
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


func _apply_state() -> void:
	if _board != null:
		_board.call("set_units", _state.get("units", []), CombatCore.active_unit_id(_state))
	if _status_label == null:
		return
	var status: String = String(_state.get("status", ""))
	if _end_turn_button != null:
		_end_turn_button.disabled = status != CombatCore.STATUS_ONGOING
	if status == CombatCore.STATUS_VICTORY:
		_status_label.text = Loc.t(&"ui.battle.status.victory")
		return
	if status == CombatCore.STATUS_DEFEAT:
		_status_label.text = Loc.t(&"ui.battle.status.defeat")
		return
	var active: Dictionary = CombatCore.active_unit(_state)
	_status_label.text = Loc.t(
		&"ui.battle.status.turn",
		[
			_unit_display_name(active),
			int(active.get("ap", 0)),
			int(_state.get("round", 1)),
		]
	)


func _unit_display_name(unit: Dictionary) -> String:
	if String(unit.get("team", "")) == CombatCore.TEAM_PLAYER:
		return Loc.t(&"ui.battle.unit.player")
	return Loc.t(&"ui.battle.unit.enemy")


func _build_ui() -> void:
	var background_layer := CanvasLayer.new()
	background_layer.name = "BackgroundLayer"
	background_layer.layer = -1
	add_child(background_layer)
	var background := ColorRect.new()
	background.name = "Background"
	background.color = Color("0f1418")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background_layer.add_child(background)

	var ui_layer := CanvasLayer.new()
	ui_layer.name = "UILayer"
	ui_layer.layer = 5
	add_child(ui_layer)
	var margin := MarginContainer.new()
	margin.name = "HUD"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	ui_layer.add_child(margin)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	var title := Label.new()
	title.name = "Title"
	title.text = Loc.t(&"ui.battle.title")
	title.add_theme_font_size_override("font_size", 20)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(title)
	_status_label = Label.new()
	_status_label.name = "Status"
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_status_label)
	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = Loc.t(&"ui.battle.hint")
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.custom_minimum_size = Vector2(360, 0)
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_hint_label)
	var buttons := HBoxContainer.new()
	buttons.name = "Buttons"
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	_end_turn_button = Button.new()
	_end_turn_button.name = "EndTurn"
	_end_turn_button.text = Loc.t(&"ui.battle.button.end_turn")
	_end_turn_button.pressed.connect(_on_end_turn_pressed)
	buttons.add_child(_end_turn_button)
	_restart_button = Button.new()
	_restart_button.name = "Restart"
	_restart_button.text = Loc.t(&"ui.battle.button.restart")
	_restart_button.pressed.connect(_on_restart_pressed)
	buttons.add_child(_restart_button)
