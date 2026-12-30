extends Control
## Экран создания персонажа (T-006): пресет → характеристики → перки → подтверждение.
## Правила и валидация — только CharacterRules; здесь отображение и передача действий.

const CharacterCore := preload("res://scripts/core/character_rules.gd")
const PRESETS_PATH := "res://data/characters/presets.json"
const PERKS_DIR := "res://data/perks"

signal confirmed(actor: Dictionary)

var _initialized: bool = false
var _presets: Dictionary = {}
var _perks: Dictionary = {}
var _preset_id: String = ""
var _attributes: Dictionary = {}
var _perks_build: Dictionary = {}

var _preset_buttons: Dictionary = {}
var _preset_detail_label: Label
var _attribute_points_label: Label
var _attribute_value_labels: Dictionary = {}
var _attribute_minus_buttons: Dictionary = {}
var _attribute_plus_buttons: Dictionary = {}
var _perk_points_label: Label
var _perk_checks: Dictionary = {}
var _error_label: Label
var _confirm_button: Button


func _ready() -> void:
	_ensure_initialized()


## Сбросить экран к стартовому состоянию (первый пресет, характеристики 2, без перков).
func reset() -> void:
	_ensure_initialized()
	_reset_state()
	_refresh()


func select_preset(preset_id: String) -> void:
	_ensure_initialized()
	if not _presets.has(preset_id) or not (_presets[preset_id] is Dictionary):
		return
	_preset_id = preset_id
	# При смене пресета пул перков меняется — выбранные перки сбрасываются.
	_perks_build = {"preset": _preset_id, "perks": []}
	_refresh()


func adjust_attribute(attribute: String, delta: int) -> void:
	_ensure_initialized()
	if not CharacterCore.can_adjust_attribute(_attributes, attribute, delta):
		return
	_attributes = CharacterCore.adjust_attribute(_attributes, attribute, delta)
	_refresh()


func toggle_perk(perk_id: String) -> void:
	_ensure_initialized()
	var build: Dictionary = {"preset": _preset_id, "perks": _current_perks()}
	_perks_build = CharacterCore.toggle_perk(build, perk_id, _presets, _perks)
	_refresh()


## Подтвердить сборку: возвращает актора или {} при ошибках валидации.
func confirm() -> Dictionary:
	_ensure_initialized()
	var actor: Dictionary = CharacterCore.make_actor(_preset_id, _attributes, _current_perks(), _presets)
	if not CharacterCore.validate_actor(actor, _presets, _perks).is_empty():
		_refresh()
		return {}
	confirmed.emit(actor)
	return actor


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_load_data()
	_reset_state()
	_build_ui()
	_refresh()


func _reset_state() -> void:
	_preset_id = CharacterCore.PRESET_IDS[0] if not CharacterCore.PRESET_IDS.is_empty() else ""
	_attributes = CharacterCore.starting_attributes()
	_perks_build = {"preset": _preset_id, "perks": []}


func _load_data() -> void:
	_presets = {}
	_perks = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_PATH))
	if parsed is Dictionary:
		_presets = parsed
	for perk_id in CharacterCore.PERK_IDS:
		var path: String = "%s/%s.json" % [PERKS_DIR, perk_id]
		if not FileAccess.file_exists(path):
			continue
		var perk_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if perk_parsed is Dictionary:
			_perks[perk_id] = perk_parsed


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("0f1418")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var title := Label.new()
	title.name = "Title"
	title.text = Loc.t(&"ui.creation.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	column.add_child(title)

	var preset_row := HBoxContainer.new()
	preset_row.alignment = BoxContainer.ALIGNMENT_CENTER
	preset_row.add_theme_constant_override("separation", 12)
	column.add_child(preset_row)
	for preset_id in CharacterCore.PRESET_IDS:
		var button := Button.new()
		button.name = "Preset_%s" % preset_id
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(200, 0)
		var preset: Variant = _presets.get(preset_id, null)
		var name_key: String = "ui.preset.%s.name" % preset_id
		if preset is Dictionary and (preset as Dictionary).has("name_key"):
			name_key = String((preset as Dictionary)["name_key"])
		button.text = Loc.t(StringName(name_key))
		button.pressed.connect(select_preset.bind(preset_id))
		preset_row.add_child(button)
		_preset_buttons[preset_id] = button

	_preset_detail_label = Label.new()
	_preset_detail_label.name = "PresetDetails"
	_preset_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preset_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_preset_detail_label)

	var main_row := HBoxContainer.new()
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_row.add_theme_constant_override("separation", 24)
	column.add_child(main_row)

	var attributes_box := VBoxContainer.new()
	attributes_box.custom_minimum_size = Vector2(420, 0)
	attributes_box.add_theme_constant_override("separation", 8)
	main_row.add_child(attributes_box)

	var attributes_title := Label.new()
	attributes_title.text = Loc.t(&"ui.creation.attributes_title")
	attributes_title.add_theme_font_size_override("font_size", 18)
	attributes_box.add_child(attributes_title)

	_attribute_points_label = Label.new()
	_attribute_points_label.name = "AttributePointsLeft"
	attributes_box.add_child(_attribute_points_label)

	for attribute in CharacterCore.ATTRIBUTES:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		attributes_box.add_child(row)
		var name_label := Label.new()
		name_label.custom_minimum_size = Vector2(150, 0)
		var attr_key: StringName = StringName("ui.attribute.%s" % attribute)
		name_label.text = Loc.t(attr_key)
		row.add_child(name_label)
		var minus_button := Button.new()
		minus_button.text = Loc.t(&"ui.creation.button.minus")
		minus_button.custom_minimum_size = Vector2(40, 32)
		minus_button.pressed.connect(adjust_attribute.bind(attribute, -1))
		row.add_child(minus_button)
		_attribute_minus_buttons[attribute] = minus_button
		var value_label := Label.new()
		value_label.custom_minimum_size = Vector2(36, 0)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(value_label)
		_attribute_value_labels[attribute] = value_label
		var plus_button := Button.new()
		plus_button.text = Loc.t(&"ui.creation.button.plus")
		plus_button.custom_minimum_size = Vector2(40, 32)
		plus_button.pressed.connect(adjust_attribute.bind(attribute, 1))
		row.add_child(plus_button)
		_attribute_plus_buttons[attribute] = plus_button

	var attributes_hint := Label.new()
	attributes_hint.text = Loc.t(&"ui.creation.attributes_hint")
	attributes_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	attributes_hint.modulate = Color(0.75, 0.8, 0.84)
	attributes_box.add_child(attributes_hint)

	var perks_box := VBoxContainer.new()
	perks_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	perks_box.add_theme_constant_override("separation", 6)
	main_row.add_child(perks_box)

	var perks_title := Label.new()
	perks_title.text = Loc.t(&"ui.creation.perks_title")
	perks_title.add_theme_font_size_override("font_size", 18)
	perks_box.add_child(perks_title)

	_perk_points_label = Label.new()
	_perk_points_label.name = "PerkPointsSummary"
	perks_box.add_child(_perk_points_label)

	var perks_hint := Label.new()
	perks_hint.text = Loc.t(&"ui.creation.perks_hint")
	perks_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	perks_hint.modulate = Color(0.75, 0.8, 0.84)
	perks_box.add_child(perks_hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 180)
	perks_box.add_child(scroll)
	var perk_list := VBoxContainer.new()
	perk_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	perk_list.add_theme_constant_override("separation", 4)
	scroll.add_child(perk_list)

	for perk_id in CharacterCore.PERK_IDS:
		var def: Variant = _perks.get(perk_id, null)
		if not (def is Dictionary):
			continue
		var check := CheckBox.new()
		check.name = "Perk_%s" % perk_id
		check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_key: String = String((def as Dictionary).get("name_key", "ui.perk.%s.name" % perk_id))
		var desc_key: String = String((def as Dictionary).get("description_key", ""))
		var cost: int = int((def as Dictionary).get("cost", 0))
		check.text = Loc.t(
			&"ui.creation.perk_option",
			[Loc.t(StringName(name_key)), cost, Loc.t(StringName(desc_key))]
		)
		check.pressed.connect(toggle_perk.bind(perk_id))
		perk_list.add_child(check)
		_perk_checks[perk_id] = check

	_error_label = Label.new()
	_error_label.name = "ValidationError"
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.modulate = Color(0.95, 0.55, 0.45)
	column.add_child(_error_label)

	var confirm_row := HBoxContainer.new()
	confirm_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(confirm_row)
	_confirm_button = Button.new()
	_confirm_button.name = "Confirm"
	_confirm_button.custom_minimum_size = Vector2(260, 42)
	_confirm_button.text = Loc.t(&"ui.creation.button.confirm")
	_confirm_button.pressed.connect(confirm)
	confirm_row.add_child(_confirm_button)


func _current_perks() -> Array:
	var value: Variant = _perks_build.get("perks", [])
	if value is Array:
		return (value as Array).duplicate()
	return []


func _refresh() -> void:
	var build: Dictionary = {"preset": _preset_id, "perks": _current_perks()}
	_perks_build = build
	for preset_id in _preset_buttons.keys():
		(_preset_buttons[preset_id] as Button).set_pressed_no_signal(preset_id == _preset_id)
	_update_preset_details()
	_attribute_points_label.text = Loc.t(
		&"ui.creation.attributes_left",
		[CharacterCore.attribute_points_left(_attributes)]
	)
	for attribute in CharacterCore.ATTRIBUTES:
		(_attribute_value_labels[attribute] as Label).text = str(int(_attributes.get(attribute, 0)))
		(_attribute_minus_buttons[attribute] as Button).disabled = not CharacterCore.can_adjust_attribute(
			_attributes, attribute, -1
		)
		(_attribute_plus_buttons[attribute] as Button).disabled = not CharacterCore.can_adjust_attribute(
			_attributes, attribute, 1
		)
	var summary: Dictionary = CharacterCore.perk_points_summary(build, _presets, _perks)
	_perk_points_label.text = Loc.t(
		&"ui.creation.perk_points",
		[int(summary["spent"]), int(summary["budget"]), int(summary["left"])]
	)
	var selected: Array = build.get("perks", [])
	for perk_id in _perk_checks.keys():
		var check: CheckBox = _perk_checks[perk_id]
		var perk_text: String = String(perk_id)
		check.set_pressed_no_signal(selected.has(perk_text))
		var candidate: Dictionary = CharacterCore.toggle_perk(build, perk_text, _presets, _perks)
		var candidate_perks: Variant = candidate.get("perks", [])
		var accepted: bool = false
		if candidate_perks is Array:
			accepted = (candidate_perks as Array).has(perk_text) != selected.has(perk_text)
		check.disabled = not accepted
	_update_validation()


func _update_preset_details() -> void:
	var preset: Variant = _presets.get(_preset_id, null)
	if not (preset is Dictionary):
		_preset_detail_label.text = ""
		return
	var name_key: String = String((preset as Dictionary).get("name_key", "ui.preset.%s.name" % _preset_id))
	var points: int = int((preset as Dictionary).get("perk_points", 0))
	var skills: Dictionary = CharacterCore.preset_skills(_preset_id, _presets)
	var parts: PackedStringArray = PackedStringArray()
	for skill in CharacterCore.SKILLS:
		if skills.has(skill):
			var skill_key: StringName = StringName("ui.skill.%s" % skill)
			parts.append(
				Loc.t(&"ui.creation.skill_value", [Loc.t(skill_key), int(skills[skill])])
			)
	_preset_detail_label.text = Loc.t(
		&"ui.creation.preset_details",
		[Loc.t(StringName(name_key)), points, ", ".join(parts)]
	)


func _update_validation() -> void:
	var actor: Dictionary = CharacterCore.make_actor(_preset_id, _attributes, _current_perks(), _presets)
	var errors: Array[String] = CharacterCore.validate_actor(actor, _presets, _perks)
	_confirm_button.disabled = not errors.is_empty()
	_error_label.text = "" if errors.is_empty() else _error_text(errors[0])


func _error_text(code: String) -> String:
	match code.get_slice(":", 0):
		"attribute_total":
			return Loc.t(&"ui.creation.error.attribute_total")
		"attribute_range", "attribute_missing", "attribute_type", "attributes_missing":
			return Loc.t(&"ui.creation.error.attributes")
		"perk_points_exceeded":
			return Loc.t(&"ui.creation.error.perk_points")
		"perk_negative_limit":
			return Loc.t(&"ui.creation.error.perk_negative_limit")
		"perk_exclusive":
			return Loc.t(&"ui.creation.error.perk_exclusive")
		_:
			return Loc.t(&"ui.creation.error.generic")
