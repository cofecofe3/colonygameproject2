extends Node2D
## Сцена исследования T-015: адаптер MapBoard ↔ ExplorationRules/WorldData.
## Правила движения, объектов и переходов — в core; здесь ввод, смена карты и HUD.

const ExplorationCore := preload("res://scripts/core/exploration_rules.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const ExplorationHudScript := preload("res://scripts/ui/exploration_hud.gd")

signal location_changed(location_id: String)
signal interaction_outcome(outcome: Dictionary)
signal dialog_requested(scene_id: String)
signal battle_requested(battle_id: String)
signal loot_requested(item_id: String, count: int)

var _initialized: bool = false
var _board: Node2D
var _hud: CanvasLayer
var _maps: Dictionary = {}
var _map: Dictionary = {}
var _state: Dictionary = {}
var _status_key: String = ""
var _status_args: Array = []
var _hover_cell: Vector2i = GridCore.INVALID_CELL


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_board = get_node_or_null("MapBoard") as Node2D
	_build_ui()
	if _board != null:
		if _board.has_signal(&"cell_clicked") and not _board.is_connected(&"cell_clicked", _on_board_cell_clicked):
			_board.connect(&"cell_clicked", _on_board_cell_clicked)
		if _board.has_signal(&"cell_hovered") and not _board.is_connected(&"cell_hovered", _on_board_cell_hovered):
			_board.connect(&"cell_hovered", _on_board_cell_hovered)
		if _board.has_signal(&"move_requested") and not _board.is_connected(&"move_requested", _on_board_move_requested):
			_board.connect(&"move_requested", _on_board_move_requested)
		if _board.has_signal(&"interact_requested") and not _board.is_connected(&"interact_requested", _on_board_interact_requested):
			_board.connect(&"interact_requested", _on_board_interact_requested)
	_maps = WorldData.load_maps()
	if _state.is_empty():
		_start_at(WorldData.START_LOCATION, null)


## Начать/перезапустить исследование в указанной локации (по умолчанию — хаб).
func start_exploration(location_id: String = "", spawn_cell: Variant = null) -> Dictionary:
	_ensure_initialized()
	var target_id: String = location_id if not location_id.is_empty() else WorldData.START_LOCATION
	return _start_at(target_id, spawn_cell)


func get_state() -> Dictionary:
	_ensure_initialized()
	return _state.duplicate(true)


func get_map() -> Dictionary:
	_ensure_initialized()
	return _map.duplicate(true)


func get_maps() -> Dictionary:
	_ensure_initialized()
	return _maps.duplicate(true)


func get_board() -> Node2D:
	_ensure_initialized()
	return _board


func get_hud() -> CanvasLayer:
	_ensure_initialized()
	return _hud


func get_available_interaction() -> Dictionary:
	_ensure_initialized()
	return ExplorationCore.available_interactable(_state, _map)


func get_view() -> Dictionary:
	_ensure_initialized()
	return _build_view()


## Клик по клетке: объект в зоне взаимодействия — взаимодействие, иначе перемещение.
func click_cell(cell: Vector2i) -> Dictionary:
	_ensure_initialized()
	if _state.is_empty() or not GridCore.in_bounds(cell):
		return _state.duplicate(true)
	var available: Dictionary = ExplorationCore.available_interactable(_state, _map)
	if not available.is_empty():
		var object_cell: Variant = available.get("cell", null)
		if object_cell is Vector2i and object_cell == cell:
			interact()
			return _state.duplicate(true)
	return move_to_cell(cell)


## Перемещение в достижимую клетку (клик по карте) с проверкой перехода.
func move_to_cell(cell: Vector2i) -> Dictionary:
	_ensure_initialized()
	if _state.is_empty() or not GridCore.in_bounds(cell):
		return _state.duplicate(true)
	var next: Dictionary = ExplorationCore.move_to(_state, _map, cell)
	return _commit_move(next)


## Шаг на одну клетку по направлению WASD/стрелок (up/right/down/left).
func move_direction(direction: String) -> Dictionary:
	_ensure_initialized()
	if _state.is_empty():
		return _state.duplicate(true)
	var next: Dictionary = ExplorationCore.step(_state, _map, direction)
	return _commit_move(next)


## Взаимодействие с ближайшим доступным объектом; возвращает outcome или {}.
func interact() -> Dictionary:
	_ensure_initialized()
	if _state.is_empty():
		return {}
	var result: Dictionary = ExplorationCore.interact(_state, _map)
	var outcome_value: Variant = result.get("outcome", {})
	if not (outcome_value is Dictionary) or (outcome_value as Dictionary).is_empty():
		return {}
	var outcome: Dictionary = (outcome_value as Dictionary).duplicate(true)
	var next_state: Variant = result.get("state", {})
	if next_state is Dictionary:
		_state = next_state
	_dispatch_outcome(outcome)
	_update_highlights()
	_refresh_hud()
	interaction_outcome.emit(outcome.duplicate(true))
	return outcome


func _commit_move(next: Dictionary) -> Dictionary:
	if next == _state:
		return _state.duplicate(true)
	_state = next
	_after_player_moved()
	return _state.duplicate(true)


func _after_player_moved() -> void:
	var cell_value: Variant = _state.get("player_cell", GridCore.INVALID_CELL)
	if not (cell_value is Vector2i):
		return
	var player_cell: Vector2i = cell_value
	var transition: Dictionary = ExplorationCore.transition_at(_map, player_cell)
	if not transition.is_empty():
		var to_id: String = String(transition.get("to", ""))
		var target_value: Variant = _maps.get(to_id, {})
		if target_value is Dictionary and not (target_value as Dictionary).is_empty():
			var target_map: Dictionary = target_value
			var spawn_cell: Vector2i = transition.get("spawn", GridCore.INVALID_CELL)
			_map = target_map
			_state = ExplorationCore.change_location(_state, to_id, _map, spawn_cell)
			_status_key = "ui.explore.status.entered"
			_status_args = [Loc.t(StringName(String(_map.get("name_key", ""))))]
			if _board != null:
				_board.call("apply_map", _map, _state)
			_update_highlights()
			_refresh_hud()
			location_changed.emit(to_id)
			return
	if _board != null:
		_board.call("set_player_cell", player_cell)
	_update_highlights()
	_refresh_hud()


func _dispatch_outcome(outcome: Dictionary) -> void:
	var action: String = String(outcome.get("type", ""))
	match action:
		ExplorationCore.ACTION_MESSAGE:
			_status_key = String(outcome.get("text_key", ""))
			_status_args = []
		ExplorationCore.ACTION_DIALOG:
			var scene_id: String = String(outcome.get("scene_id", ""))
			dialog_requested.emit(scene_id)
			var layout: Node = DialogBridge.start_scene(StringName(scene_id))
			if layout == null:
				_status_key = "ui.explore.status.dialog_unavailable"
				_status_args = []
			else:
				_status_key = String(outcome.get("text_key", ""))
				_status_args = []
		ExplorationCore.ACTION_BATTLE:
			var battle_id: String = String(outcome.get("battle_id", ""))
			battle_requested.emit(battle_id)
			_status_key = "ui.explore.status.battle"
			_status_args = [battle_id]
		ExplorationCore.ACTION_LOOT:
			var item_id: String = String(outcome.get("item_id", ""))
			var count: int = int(outcome.get("count", 1))
			loot_requested.emit(item_id, count)
			var text_key: String = String(outcome.get("text_key", ""))
			if not text_key.is_empty():
				_status_key = text_key
				_status_args = []
			else:
				_status_key = "ui.explore.status.loot"
				_status_args = [item_id, count]


func _start_at(location_id: String, spawn_cell: Variant) -> Dictionary:
	var map_value: Variant = _maps.get(location_id, {})
	if not (map_value is Dictionary) or (map_value as Dictionary).is_empty():
		return {}
	_map = map_value
	_state = ExplorationCore.create_state(location_id, _map, spawn_cell)
	_status_key = "ui.explore.status.entered"
	_status_args = [Loc.t(StringName(String(_map.get("name_key", ""))))]
	if _board != null:
		_board.call("apply_map", _map, _state)
	_update_highlights()
	_refresh_hud()
	return _state.duplicate(true)


func _update_highlights() -> void:
	if _board == null:
		return
	var zones: Dictionary = {}
	var used: Variant = _state.get("used_objects", [])
	var interact_cells: Array[Vector2i] = ExplorationCore.interactable_cells(_map, used)
	if not interact_cells.is_empty():
		zones["interactable"] = interact_cells
	var transition_cells: Array[Vector2i] = ExplorationCore.transition_cells(_map)
	if not transition_cells.is_empty():
		zones["transition"] = transition_cells
	var available: Dictionary = ExplorationCore.available_interactable(_state, _map)
	if not available.is_empty():
		var cell_value: Variant = available.get("cell", null)
		if cell_value is Vector2i:
			zones["usable"] = [cell_value]
	_board.call("set_highlights", zones)


func _build_view() -> Dictionary:
	var available: Dictionary = ExplorationCore.available_interactable(_state, _map)
	return {
		"location_key": String(_map.get("name_key", "")),
		"can_interact": not available.is_empty(),
		"prompt_key": String(available.get("label_key", "")),
		"status_key": _status_key,
		"status_args": _status_args.duplicate(true),
	}


func _refresh_hud() -> void:
	if _hud != null:
		_hud.call("update", _build_view())


func _build_ui() -> void:
	_hud = ExplorationHudScript.new()
	_hud.name = "UILayer"
	add_child(_hud)
	_hud.call("build")
	_hud.connect(&"interact_pressed", _on_hud_interact_pressed)


func _on_board_cell_clicked(cell: Vector2i) -> void:
	click_cell(cell)


func _on_board_cell_hovered(cell: Vector2i) -> void:
	_hover_cell = cell


func _on_board_move_requested(direction: String) -> void:
	move_direction(direction)


func _on_board_interact_requested() -> void:
	interact()


func _on_hud_interact_pressed() -> void:
	interact()
