extends CanvasLayer
## Боевой HUD T-014: состояние, панель действий, прогноз проверки, журнал боя.
## Только отображает переданные данные и сообщает о нажатиях; правила — в core.

const CombatCore := preload("res://scripts/core/combat_rules.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")

signal action_pressed(action: String)
signal confirm_pressed
signal cancel_pressed
signal end_turn_pressed
signal restart_pressed

var _built: bool = false
var _status_label: Label
var _vitals_label: Label
var _weapon_label: Label
var _turn_order_label: Label
var _hint_label: Label
var _forecast_label: Label
var _log_label: Label
var _action_buttons: Dictionary = {}
var _confirm_button: Button
var _cancel_button: Button
var _end_turn_button: Button
var _restart_button: Button


func build() -> void:
	if _built:
		return
	_built = true
	layer = 5
	_build_hud()
	_build_log_panel()


func update(state: Dictionary, view: Dictionary) -> void:
	if not _built:
		return
	var status: String = String(state.get("status", CombatCore.STATUS_ONGOING))
	var active: Dictionary = CombatCore.active_unit(state)
	if _status_label != null:
		if status == CombatCore.STATUS_VICTORY:
			_status_label.text = Loc.t(&"ui.battle.status.victory")
		elif status == CombatCore.STATUS_DEFEAT:
			_status_label.text = Loc.t(&"ui.battle.status.defeat")
		else:
			_status_label.text = Loc.t(&"ui.battle.status.turn", [
				BattleText.status_unit_name(active),
				int(active.get("ap", 0)),
				int(state.get("round", 1)),
			])
	if _vitals_label != null:
		_vitals_label.text = Loc.t(&"ui.battle.hud.vitals", [
			int(active.get("hp", 0)),
			int(active.get("max_hp", 0)),
			int(active.get("ap", 0)),
		])
	if _weapon_label != null:
		_weapon_label.text = Loc.t(&"ui.battle.hud.weapon", [
			BattleText.weapon_name(state, active),
			BattleText.jam_name(active),
		])
	if _turn_order_label != null:
		_turn_order_label.text = Loc.t(&"ui.battle.hud.turn_order", [
			_turn_order_text(state),
		])
	if _forecast_label != null:
		var forecast_value: Variant = view.get("forecast", {})
		var forecast: Dictionary = {}
		if forecast_value is Dictionary:
			forecast = forecast_value
		_forecast_label.text = BattleText.format_forecast(state, forecast)
	if _log_label != null:
		var log_value: Variant = state.get("log", [])
		var entries: Array = []
		if log_value is Array:
			entries = log_value
		_log_label.text = BattleText.format_log(state, entries)
	var availability_value: Variant = view.get("availability", {})
	var availability: Dictionary = {}
	if availability_value is Dictionary:
		availability = availability_value
	var mode: String = String(view.get("mode", "move"))
	for action_id in _action_buttons.keys():
		var action_button: Button = _action_buttons[action_id] as Button
		if action_button == null:
			continue
		action_button.disabled = not bool(availability.get(action_id, false))
		action_button.set_pressed_no_signal(mode == String(action_id))
	var pending_value: Variant = view.get("pending", {})
	var has_pending: bool = pending_value is Dictionary and not (pending_value as Dictionary).is_empty()
	if _confirm_button != null:
		_confirm_button.disabled = not has_pending
	if _cancel_button != null:
		_cancel_button.disabled = not has_pending and mode == "move"
	if _end_turn_button != null:
		_end_turn_button.disabled = not bool(availability.get("end_turn", false))


func _build_hud() -> void:
	var margin := MarginContainer.new()
	margin.name = "HUD"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	var title := Label.new()
	title.name = "Title"
	title.text = Loc.t(&"ui.battle.title")
	title.add_theme_font_size_override("font_size", 20)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(title)
	_status_label = _make_label("Status", column, 420)
	_vitals_label = _make_label("Vitals", column, 420)
	_weapon_label = _make_label("Weapon", column, 420)
	_turn_order_label = _make_label("TurnOrder", column, 420)
	_hint_label = _make_label("Hint", column, 420)
	_hint_label.text = Loc.t(&"ui.battle.hint")
	var actions := GridContainer.new()
	actions.name = "Actions"
	actions.columns = 3
	actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 6)
	column.add_child(actions)
	_add_action_button(actions, "Move", "move", "ui.battle.action.move")
	_add_action_button(actions, "Attack", "attack", "ui.battle.action.attack")
	_add_action_button(actions, "Aimed", "aimed", "ui.battle.action.aimed")
	_add_action_button(actions, "Push", "push", "ui.battle.action.push")
	_add_action_button(actions, "Grenade", "grenade", "ui.battle.action.grenade")
	_add_action_button(actions, "Repair", "repair", "ui.battle.action.repair")
	var buttons := HBoxContainer.new()
	buttons.name = "Buttons"
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.add_theme_constant_override("separation", 6)
	column.add_child(buttons)
	_end_turn_button = _make_button(buttons, "EndTurn", "ui.battle.button.end_turn")
	_end_turn_button.pressed.connect(func() -> void: end_turn_pressed.emit())
	_confirm_button = _make_button(buttons, "Confirm", "ui.battle.button.confirm")
	_confirm_button.pressed.connect(func() -> void: confirm_pressed.emit())
	_cancel_button = _make_button(buttons, "Cancel", "ui.battle.button.cancel")
	_cancel_button.pressed.connect(func() -> void: cancel_pressed.emit())
	_restart_button = _make_button(buttons, "Restart", "ui.battle.button.restart")
	_restart_button.pressed.connect(func() -> void: restart_pressed.emit())
	_forecast_label = _make_label("Forecast", column, 420)
	_forecast_label.text = Loc.t(&"ui.battle.forecast.none")


func _build_log_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "LogPanel"
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -356.0
	panel.offset_right = -16.0
	panel.offset_top = 16.0
	panel.offset_bottom = 430.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.11, 0.72)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var list := VBoxContainer.new()
	list.name = "List"
	list.add_theme_constant_override("separation", 4)
	list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(list)
	var title := Label.new()
	title.name = "Title"
	title.text = Loc.t(&"ui.battle.log.title")
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.name = "LogScroll"
	scroll.custom_minimum_size = Vector2(318, 350)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list.add_child(scroll)
	_log_label = Label.new()
	_log_label.name = "Log"
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.custom_minimum_size = Vector2(310, 0)
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(_log_label)


func _make_label(node_name: String, parent: Node, min_width: float) -> Label:
	var label := Label.new()
	label.name = node_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(min_width, 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _add_action_button(
	parent: Node,
	node_name: String,
	action_id: String,
	text_key: StringName
) -> void:
	var button := Button.new()
	button.name = node_name
	button.text = Loc.t(text_key)
	button.toggle_mode = true
	button.pressed.connect(_on_action_button_pressed.bind(action_id))
	parent.add_child(button)
	_action_buttons[action_id] = button


func _make_button(parent: Node, node_name: String, text_key: StringName) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = Loc.t(text_key)
	parent.add_child(button)
	return button


func _on_action_button_pressed(action_id: String) -> void:
	action_pressed.emit(action_id)


func _turn_order_text(state: Dictionary) -> String:
	var ids: Array[String] = CombatCore.turn_order(state)
	var names: PackedStringArray = PackedStringArray()
	for unit_id in ids:
		names.append(BattleText.unit_name(state, unit_id))
	return Loc.t(&"ui.battle.hud.turn_separator").join(names)
