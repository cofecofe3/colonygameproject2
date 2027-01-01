extends CanvasLayer
## HUD исследования T-015: локация, подсказка, статус взаимодействия и кнопка.
## Только отображает переданные ключи/данные и шлёт сигнал; правила — в core.

signal interact_pressed

var _built: bool = false
var _location_label: Label
var _hint_label: Label
var _status_label: Label
var _prompt_label: Label
var _interact_button: Button


func build() -> void:
	if _built:
		return
	_built = true
	layer = 5
	_build_info_panel()
	_build_action_panel()


func update(view: Dictionary) -> void:
	if not _built:
		return
	var location_key: String = String(view.get("location_key", ""))
	if _location_label != null:
		if location_key.is_empty():
			_location_label.text = ""
		else:
			_location_label.text = Loc.t(&"ui.explore.title", [Loc.t(StringName(location_key))])
	if _status_label != null:
		var status_key: String = String(view.get("status_key", ""))
		var status_text: String = ""
		if not status_key.is_empty():
			var args_value: Variant = view.get("status_args", [])
			var args: Array = args_value if args_value is Array else []
			status_text = Loc.t(StringName(status_key), args)
		_status_label.text = status_text
		_status_label.visible = not status_text.is_empty()
	var can_interact: bool = bool(view.get("can_interact", false))
	var prompt_key: String = String(view.get("prompt_key", ""))
	if _prompt_label != null:
		if can_interact and not prompt_key.is_empty():
			_prompt_label.text = Loc.t(&"ui.explore.prompt", [Loc.t(StringName(prompt_key))])
		else:
			_prompt_label.text = Loc.t(&"ui.explore.prompt.none")
	if _interact_button != null:
		_interact_button.disabled = not can_interact


func _build_info_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "InfoPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = 12.0
	panel.offset_top = 12.0
	panel.offset_right = 412.0
	panel.offset_bottom = 200.0
	add_child(panel)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	_location_label = _make_label("Location", 20)
	column.add_child(_location_label)
	_status_label = _make_label("Status", 14)
	column.add_child(_status_label)
	_hint_label = _make_label("Hint", 12)
	_hint_label.text = Loc.t(&"ui.explore.hint")
	column.add_child(_hint_label)


func _build_action_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "ActionPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 0.0
	panel.anchor_top = 1.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 12.0
	panel.offset_top = -126.0
	panel.offset_right = 412.0
	panel.offset_bottom = -12.0
	add_child(panel)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	_prompt_label = _make_label("Prompt", 14)
	column.add_child(_prompt_label)
	_interact_button = Button.new()
	_interact_button.name = "Interact"
	_interact_button.text = Loc.t(&"ui.explore.button.interact")
	_interact_button.disabled = true
	_interact_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_interact_button.pressed.connect(_on_interact_pressed)
	column.add_child(_interact_button)


func _make_label(label_name: String, font_size: int) -> Label:
	var label := Label.new()
	label.name = label_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(372.0, 0.0)
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _on_interact_pressed() -> void:
	interact_pressed.emit()
