extends Control
## Временная стартовая сцена (T-005): вход в демо-диалог с проверками навыка
## и характеристики, чтобы пройти его вручную и увидеть награды в состоянии.
## Заменяется титульным экраном и игровым циклом в следующих задачах.

var _start_button: Button
var _status_label: Label


func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color("0f1418")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(560, 0)
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)

	var title := Label.new()
	title.name = "Title"
	title.text = Loc.t(&"ui.main.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	_start_button = Button.new()
	_start_button.name = "StartDialogDemo"
	_start_button.text = Loc.t(&"ui.main.start_dialog_demo")
	_start_button.pressed.connect(_on_start_dialog_pressed)
	column.add_child(_start_button)

	_status_label = Label.new()
	_status_label.name = "Status"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_status_label)

	Game.state_changed.connect(_update_status)
	Dialogic.timeline_started.connect(_on_timeline_started)
	Dialogic.timeline_ended.connect(_on_timeline_ended)

	Game.start_run(Game.DEFAULT_SEED)
	Game.set_actor(_demo_actor())
	_update_status()


func _demo_actor() -> Dictionary:
	# Механик с ХАР 4: [Механика 3|12] и [ХАР 4|12] в демо-диалоге.
	return {
		"preset": "preset_mechanic",
		"attributes": {
			"intellect": 3,
			"agility": 3,
			"strength": 3,
			"charisma": 4,
			"luck": 5,
		},
		"skills": _preset_skills("preset_mechanic"),
		"perks": [],
	}


func _preset_skills(preset_id: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/characters/presets.json")
	)
	if parsed is Dictionary:
		var preset: Variant = (parsed as Dictionary).get(preset_id, null)
		if preset is Dictionary:
			var skills: Variant = (preset as Dictionary).get("skills", null)
			if skills is Dictionary:
				return (skills as Dictionary).duplicate(true)
	return {}


func _on_start_dialog_pressed() -> void:
	DialogBridge.start_scene(&"dlg_check_demo")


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
