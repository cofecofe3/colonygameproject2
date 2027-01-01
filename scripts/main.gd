extends Control
## Стартовая сцена (T-006): создание персонажа → результат в Game.state → демо-диалог T-005.
## Состояние меняет только Game; экран создания валидирует сборку через CharacterRules.

const CreationScene: PackedScene = preload("res://scenes/character_creation/character_creation.tscn")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const PRESETS_PATH := "res://data/characters/presets.json"
const EXPLORATION_SCENE := "res://scenes/world/exploration.tscn"

var _creation: Control
var _result_root: Control
var _actor_label: Label
var _start_button: Button
var _explore_button: Button
var _restart_button: Button
var _status_label: Label
var _current_actor: Dictionary = {}


func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color("0f1418")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	_creation = CreationScene.instantiate()
	_creation.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_creation)
	_creation.connect(&"confirmed", _on_actor_confirmed)

	_result_root = CenterContainer.new()
	_result_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_root.visible = false
	add_child(_result_root)

	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(640, 0)
	column.add_theme_constant_override("separation", 16)
	_result_root.add_child(column)

	var title := Label.new()
	title.name = "Title"
	title.text = Loc.t(&"ui.main.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	column.add_child(title)

	_actor_label = Label.new()
	_actor_label.name = "ActorSummary"
	_actor_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_actor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_actor_label)

	_start_button = Button.new()
	_start_button.name = "StartDialogDemo"
	_start_button.text = Loc.t(&"ui.main.start_dialog_demo")
	_start_button.pressed.connect(_on_start_dialog_pressed)
	column.add_child(_start_button)

	_explore_button = Button.new()
	_explore_button.name = "StartExploration"
	_explore_button.text = Loc.t(&"ui.main.start_exploration")
	_explore_button.pressed.connect(_on_explore_pressed)
	column.add_child(_explore_button)

	_restart_button = Button.new()
	_restart_button.name = "RestartCreation"
	_restart_button.text = Loc.t(&"ui.creation.button.restart")
	_restart_button.pressed.connect(_on_restart_pressed)
	column.add_child(_restart_button)

	_status_label = Label.new()
	_status_label.name = "Status"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_status_label)

	Game.state_changed.connect(_update_status)
	Dialogic.timeline_started.connect(_on_timeline_started)
	Dialogic.timeline_ended.connect(_on_timeline_ended)

	Game.start_run(Game.DEFAULT_SEED)
	_update_status()


func _on_actor_confirmed(actor: Dictionary) -> void:
	_current_actor = actor.duplicate(true)
	# start_run сбрасывает состояние, поэтому актор записывается после него.
	Game.start_run(Game.DEFAULT_SEED)
	Game.set_actor(_current_actor)
	_actor_label.text = _actor_summary(_current_actor)
	_creation.hide()
	_result_root.show()
	_update_status()


func _on_restart_pressed() -> void:
	Game.start_run(Game.DEFAULT_SEED)
	_current_actor = {}
	_result_root.hide()
	_creation.show()
	_creation.call("reset")
	_update_status()


func _on_start_dialog_pressed() -> void:
	DialogBridge.start_scene(&"dlg_check_demo")


func _on_explore_pressed() -> void:
	get_tree().change_scene_to_file(EXPLORATION_SCENE)


func _on_timeline_started() -> void:
	_start_button.hide()


func _on_timeline_ended() -> void:
	_start_button.show()
	_update_status()


func _update_status() -> void:
	if _status_label == null:
		return
	_status_label.text = Loc.t(
		&"ui.main.demo_status",
		[int(Game.state.get("xp", 0)), Game.attitude(&"pastva")]
	)


func _actor_summary(actor: Dictionary) -> String:
	var preset_id: String = String(actor.get("preset", ""))
	var attributes_parts: PackedStringArray = PackedStringArray()
	var attributes: Variant = actor.get("attributes", {})
	if attributes is Dictionary:
		for attribute in CharacterCore.ATTRIBUTES:
			if (attributes as Dictionary).has(attribute):
				var attr_key: StringName = StringName("ui.attribute.%s.short" % attribute)
				attributes_parts.append(
					Loc.t(
						&"ui.creation.attribute_value",
						[Loc.t(attr_key), int((attributes as Dictionary)[attribute])]
					)
				)
	var skills_parts: PackedStringArray = PackedStringArray()
	var skills: Variant = actor.get("skills", {})
	if skills is Dictionary:
		for skill in CharacterCore.SKILLS:
			if (skills as Dictionary).has(skill):
				var skill_key: StringName = StringName("ui.skill.%s" % skill)
				skills_parts.append(
					Loc.t(&"ui.creation.skill_value", [Loc.t(skill_key), int((skills as Dictionary)[skill])])
				)
	var perks_parts: PackedStringArray = PackedStringArray()
	var perks: Variant = actor.get("perks", [])
	if perks is Array:
		for perk_id in perks:
			var perk_key: StringName = StringName("ui.perk.%s.name" % String(perk_id))
			perks_parts.append(Loc.t(perk_key))
	var none: String = Loc.t(&"ui.main.result_none")
	var attributes_text: String = ", ".join(attributes_parts) if not attributes_parts.is_empty() else none
	var skills_text: String = ", ".join(skills_parts) if not skills_parts.is_empty() else none
	var perks_text: String = ", ".join(perks_parts) if not perks_parts.is_empty() else none
	var lines: PackedStringArray = PackedStringArray([
		Loc.t(&"ui.main.result_preset", [_preset_name(preset_id)]),
		Loc.t(&"ui.main.result_attributes", [attributes_text]),
		Loc.t(&"ui.main.result_skills", [skills_text]),
		Loc.t(&"ui.main.result_perks", [perks_text]),
	])
	return "\n".join(lines)


func _preset_name(preset_id: String) -> String:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_PATH))
	if parsed is Dictionary:
		var preset: Variant = (parsed as Dictionary).get(preset_id, null)
		if preset is Dictionary:
			var key: String = String((preset as Dictionary).get("name_key", ""))
			if not key.is_empty():
				return Loc.t(StringName(key))
	return preset_id
