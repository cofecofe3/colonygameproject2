extends Node2D
## Боевая сцена T-014: адаптер Board ↔ CombatState/CombatPreview/CombatAI.
## Правила — в scripts/core/*, отображение — в scripts/ui/*; здесь ввод, действия и синхронизация.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const CombatAI := preload("res://scripts/core/combat_ai.gd")
const CombatPreview := preload("res://scripts/core/combat_preview.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const BattleSetup := preload("res://scripts/combat/battle_setup.gd")
const BattleHudScript := preload("res://scripts/ui/battle_hud.gd")

const PLAYER_UNIT_ID := "player"
const MODE_MOVE := "move"
const MODE_REPAIR := "repair"
const TARGET_MODES: Array[String] = ["attack", "aimed", "push", "grenade"]
const MAX_AI_TURNS_PER_FRAME: int = 8

var _initialized: bool = false
var _board: Node2D
var _hud: CanvasLayer
var _state: Dictionary = {}
var _mode: String = MODE_MOVE
var _pending: Dictionary = {}
var _hover_cell: Vector2i = GridCore.INVALID_CELL
var _forecast: Dictionary = {}
var _availability: Dictionary = {}
var _view: Dictionary = {}
var _ai_scheduled: bool = false
var _ai_running: bool = false


func _ready() -> void:
	_ensure_initialized()


func _process(_delta: float) -> void:
	if not _ai_scheduled:
		return
	run_ai_turns()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_board = get_node_or_null("Board") as Node2D
	_build_ui()
	if _board != null:
		if _board.has_signal(&"cell_clicked") and not _board.is_connected(&"cell_clicked", _on_board_cell_clicked):
			_board.connect(&"cell_clicked", _on_board_cell_clicked)
		if _board.has_signal(&"cell_hovered") and not _board.is_connected(&"cell_hovered", _on_board_cell_hovered):
			_board.connect(&"cell_hovered", _on_board_cell_hovered)
	if _state.is_empty():
		_reset_view_state()
		_state = _build_initial_state()
		_apply_state()


## Начать/перезапустить бой из данных сцены и Game.state.actor.
func start_battle() -> Dictionary:
	_ensure_initialized()
	_reset_view_state()
	_state = _build_initial_state()
	_apply_state()
	return _state.duplicate(true)


func get_state() -> Dictionary:
	_ensure_initialized()
	return _state.duplicate(true)


func get_board() -> Node2D:
	_ensure_initialized()
	return _board


func get_forecast() -> Dictionary:
	_ensure_initialized()
	return _forecast.duplicate(true)


func get_pending() -> Dictionary:
	_ensure_initialized()
	return _pending.duplicate(true)


func get_mode() -> String:
	_ensure_initialized()
	return _mode


func get_availability() -> Dictionary:
	_ensure_initialized()
	return _availability.duplicate(true)


func get_hud() -> CanvasLayer:
	_ensure_initialized()
	return _hud


## Наведение на клетку: обновляет прогноз и зоны подсветки (без изменения состояния).
func hover_cell(cell: Vector2i) -> Dictionary:
	_ensure_initialized()
	_hover_cell = cell if GridCore.in_bounds(cell) else GridCore.INVALID_CELL
	_refresh_ui()
	return _forecast.duplicate(true)


## Выбрать действие панели. Для repair сразу готовится прогноз к подтверждению.
func select_action(action: String) -> void:
	_ensure_initialized()
	if not _is_player_turn():
		return
	if action == MODE_MOVE:
		_mode = MODE_MOVE
		_pending.clear()
		_refresh_ui()
		return
	if action != MODE_REPAIR and not TARGET_MODES.has(action):
		return
	var availability: Dictionary = CombatPreview.action_availability(_state, _active_id())
	if not bool(availability.get(action, false)):
		return
	_mode = action
	_pending.clear()
	if action == MODE_REPAIR:
		var forecast: Dictionary = CombatPreview.forecast_repair_jam(_state, _active_id())
		if not forecast.is_empty():
			_pending = {"action": MODE_REPAIR}
	_refresh_ui()


## Клик по клетке: в режиме перемещения двигает сразу, в режимах действий выбирает цель.
func click_cell(cell: Vector2i) -> Dictionary:
	_ensure_initialized()
	if not _is_player_turn() or not GridCore.in_bounds(cell):
		return _state.duplicate(true)
	var active_id: String = _active_id()
	if _mode == MODE_MOVE:
		if not CombatCore.can_move_to(_state, active_id, cell):
			return _state.duplicate(true)
		_state = CombatCore.move_unit(_state, active_id, cell, Callable(Game, "check"))
		_pending.clear()
		_hover_cell = GridCore.INVALID_CELL
		_apply_state()
		return _state.duplicate(true)
	if _mode == MODE_REPAIR:
		return _state.duplicate(true)
	var forecast: Dictionary = CombatPreview.forecast_action(_state, active_id, _mode, cell)
	if forecast.is_empty():
		_pending.clear()
		_refresh_ui()
		return _state.duplicate(true)
	_pending = {"action": _mode, "cell": cell}
	var target_value: Variant = forecast.get("target_id", "")
	if target_value is String and not String(target_value).is_empty():
		_pending["target_id"] = String(target_value)
	_hover_cell = cell
	_refresh_ui()
	return _state.duplicate(true)


## Подтвердить выбранное действие: выполняет его через CombatState и обновляет сцену.
func confirm_action() -> Dictionary:
	_ensure_initialized()
	if _pending.is_empty() or not _is_player_turn():
		_pending.clear()
		_mode = MODE_MOVE
		_refresh_ui()
		return _state.duplicate(true)
	var action: String = String(_pending.get("action", ""))
	var active_id: String = _active_id()
	var check_fn: Callable = Callable(Game, "check")
	var next: Dictionary = _state
	match action:
		"attack":
			var target_id: String = _pending_target_id()
			if not target_id.is_empty():
				if CombatCore.melee_plan(_state, active_id, target_id).is_empty():
					next = CombatCore.resolve_shot(_state, active_id, target_id, false, check_fn)
				else:
					next = CombatCore.resolve_melee(_state, active_id, target_id, check_fn)
		"aimed":
			var aimed_target: String = _pending_target_id()
			if not aimed_target.is_empty():
				next = CombatCore.resolve_shot(_state, active_id, aimed_target, true, check_fn)
		"push":
			var push_target: String = _pending_target_id()
			if not push_target.is_empty():
				next = CombatCore.resolve_push(_state, active_id, push_target, check_fn)
		"grenade":
			var cell_value: Variant = _pending.get("cell", null)
			if cell_value is Vector2i:
				next = CombatCore.resolve_grenade(_state, active_id, cell_value, check_fn, Game.rng)
		"repair":
			next = CombatCore.repair_jam(_state, active_id, check_fn)
	_pending.clear()
	_mode = MODE_MOVE
	_hover_cell = GridCore.INVALID_CELL
	_state = next
	_apply_state()
	return _state.duplicate(true)


## Отменить выбор цели/действия и вернуться в режим перемещения.
func cancel_action() -> void:
	_ensure_initialized()
	_pending.clear()
	_mode = MODE_MOVE
	_hover_cell = GridCore.INVALID_CELL
	_refresh_ui()


## Конец хода (0 AP): передаёт ход следующему юниту через CombatState.
func end_turn() -> Dictionary:
	_ensure_initialized()
	if String(_state.get("status", "")) != CombatCore.STATUS_ONGOING:
		return _state.duplicate(true)
	_state = CombatCore.end_turn(_state)
	_pending.clear()
	_mode = MODE_MOVE
	_hover_cell = GridCore.INVALID_CELL
	_apply_state()
	return _state.duplicate(true)


## Синхронно провести ходы всех активных врагов (ИИ T-013) до хода игрока или конца боя.
func run_ai_turns() -> Dictionary:
	_ensure_initialized()
	if _ai_running:
		return _state.duplicate(true)
	_ai_running = true
	_ai_scheduled = false
	var stalled: bool = false
	var guard: int = 0
	while guard < MAX_AI_TURNS_PER_FRAME:
		guard += 1
		if String(_state.get("status", "")) != CombatCore.STATUS_ONGOING:
			break
		var active_id: String = CombatCore.active_unit_id(_state)
		var active: Dictionary = CombatCore.get_unit(_state, active_id)
		if active.is_empty() or String(active.get("team", "")) != CombatCore.TEAM_ENEMY:
			break
		var next: Dictionary = CombatAI.take_turn(
			_state, active_id, Callable(Game, "check"), Game.rng
		)
		if next == _state:
			stalled = true
			break
		_state = next
		_pending.clear()
		_mode = MODE_MOVE
		_apply_state()
	_ai_running = false
	if stalled:
		_ai_scheduled = false
		set_process(false)
	else:
		_sync_ai_schedule()
	return _state.duplicate(true)


func _on_board_cell_clicked(cell: Vector2i) -> void:
	click_cell(cell)


func _on_board_cell_hovered(cell: Vector2i) -> void:
	hover_cell(cell)


func _on_hud_action_pressed(action: String) -> void:
	select_action(action)


func _on_hud_confirm_pressed() -> void:
	confirm_action()


func _on_hud_cancel_pressed() -> void:
	cancel_action()


func _on_end_turn_pressed() -> void:
	end_turn()


func _on_restart_pressed() -> void:
	start_battle()


func _pending_target_id() -> String:
	var target_value: Variant = _pending.get("target_id", "")
	if target_value is String and not String(target_value).is_empty():
		return String(target_value)
	var cell_value: Variant = _pending.get("cell", null)
	if cell_value is Vector2i:
		var occupant: Dictionary = CombatCore.unit_at(_state, cell_value)
		return String(occupant.get("id", ""))
	return ""


func _active_id() -> String:
	return CombatCore.active_unit_id(_state)


func _is_player_turn() -> bool:
	if _state.is_empty() or String(_state.get("status", "")) != CombatCore.STATUS_ONGOING:
		return false
	var active: Dictionary = CombatCore.get_unit(_state, _active_id())
	return not active.is_empty() and String(active.get("team", "")) == CombatCore.TEAM_PLAYER


func _reset_view_state() -> void:
	_mode = MODE_MOVE
	_pending.clear()
	_hover_cell = GridCore.INVALID_CELL
	_forecast = {}
	_availability = {}
	_view = {}


func _build_initial_state() -> Dictionary:
	var data: Dictionary = BattleSetup.load_battle_data()
	var obstacle_cells: Array = []
	if _board != null:
		var cells_value: Variant = _board.call("get_obstacle_cells")
		if cells_value is Array:
			obstacle_cells = cells_value
	var actor: Dictionary = {}
	var actor_value: Variant = Game.state.get("actor", {})
	if actor_value is Dictionary:
		actor = actor_value
	return BattleSetup.build_state(data, obstacle_cells, actor)


func _apply_state() -> void:
	if _board != null:
		_board.call("set_units", _state.get("units", []), _active_id())
	_refresh_ui()
	_sync_ai_schedule()


func _refresh_ui() -> void:
	_refresh_view()
	if _hud != null:
		_hud.call("update", _state, _view)
	_update_board_highlights()


func _refresh_view() -> void:
	if not _is_player_turn():
		_pending.clear()
		if _mode != MODE_MOVE:
			_mode = MODE_MOVE
		_forecast = {}
	else:
		_forecast = _compute_forecast(_active_id())
	_availability = CombatPreview.action_availability(_state, PLAYER_UNIT_ID)
	_view = {
		"mode": _mode,
		"pending": _pending.duplicate(true),
		"forecast": _forecast.duplicate(true),
		"availability": _availability.duplicate(true),
	}


func _compute_forecast(active_id: String) -> Dictionary:
	if not _pending.is_empty():
		var pending_action: String = String(_pending.get("action", ""))
		if pending_action == MODE_REPAIR or pending_action == "repair_jam":
			return CombatPreview.forecast_repair_jam(_state, active_id)
		var cell_value: Variant = _pending.get("cell", null)
		if cell_value is Vector2i:
			return CombatPreview.forecast_action(
				_state, active_id, pending_action, cell_value
			)
		return {}
	if _hover_cell == GridCore.INVALID_CELL:
		return {}
	if _mode == MODE_MOVE:
		return CombatPreview.forecast_move(_state, active_id, _hover_cell)
	if _mode == MODE_REPAIR:
		return CombatPreview.forecast_repair_jam(_state, active_id)
	return CombatPreview.forecast_action(_state, active_id, _mode, _hover_cell)


func _update_board_highlights() -> void:
	if _board == null:
		return
	if not _is_player_turn():
		_board.call("clear_highlights")
		return
	var active_id: String = _active_id()
	var zones: Dictionary = {}
	if _mode == MODE_MOVE:
		var reachable: Array[Vector2i] = CombatCore.reachable_cells(_state, active_id)
		if not reachable.is_empty():
			zones["reachable"] = reachable
	if String(_forecast.get("action", "")) == "move":
		var path_value: Variant = _forecast.get("path", [])
		if path_value is Array and not (path_value as Array).is_empty():
			zones["path"] = path_value
	var target_cell: Vector2i = GridCore.INVALID_CELL
	var has_target: bool = false
	if not _pending.is_empty():
		var pending_cell: Variant = _pending.get("cell", null)
		if pending_cell is Vector2i:
			target_cell = pending_cell
			has_target = true
	elif _hover_cell != GridCore.INVALID_CELL:
		target_cell = _hover_cell
		has_target = true
	var is_target_mode: bool = TARGET_MODES.has(_mode)
	if has_target and is_target_mode:
		zones["target"] = [target_cell]
		var highlight: Dictionary = CombatPreview.highlights(_state, active_id, target_cell)
		var line_value: Variant = highlight.get("line", [])
		if line_value is Array and not (line_value as Array).is_empty():
			var line_kind: String = "los" if bool(highlight.get("los", false)) else "los_blocked"
			zones[line_kind] = line_value
		_add_zone(zones, "target_half", highlight.get("target_half", null))
		_add_zone(zones, "target_full", highlight.get("target_full", null))
		_add_zone(zones, "self_half", highlight.get("self_half", null))
		_add_zone(zones, "self_full", highlight.get("self_full", null))
	if String(_forecast.get("action", "")) == "grenade":
		_add_zone(zones, "blast", _forecast.get("blast_cells", null))
		_add_zone(zones, "scatter", _forecast.get("scatter_cells", null))
	_board.call("set_highlights", zones)


func _add_zone(zones: Dictionary, kind: String, value: Variant) -> void:
	if not (value is Array):
		return
	var cells: Array[Vector2i] = []
	for cell_value in (value as Array):
		if cell_value is Vector2i:
			cells.append(cell_value)
	if not cells.is_empty():
		zones[kind] = cells


func _sync_ai_schedule() -> void:
	var schedule: bool = false
	if not _ai_running and not _state.is_empty() and String(_state.get("status", "")) == CombatCore.STATUS_ONGOING:
		var active: Dictionary = CombatCore.get_unit(_state, _active_id())
		if not active.is_empty() and String(active.get("team", "")) == CombatCore.TEAM_ENEMY:
			schedule = true
	_ai_scheduled = schedule
	set_process(schedule)


func _build_ui() -> void:
	_hud = BattleHudScript.new()
	_hud.name = "UILayer"
	add_child(_hud)
	_hud.call("build")
	_hud.connect(&"action_pressed", _on_hud_action_pressed)
	_hud.connect(&"confirm_pressed", _on_hud_confirm_pressed)
	_hud.connect(&"cancel_pressed", _on_hud_cancel_pressed)
	_hud.connect(&"end_turn_pressed", _on_end_turn_pressed)
	_hud.connect(&"restart_pressed", _on_restart_pressed)
