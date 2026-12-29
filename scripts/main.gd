extends Control
## Временная стартовая сцена: подтверждает, что проект и автозагрузка запускаются.
## Заменяется титульным экраном и игровым циклом в следующих задачах.


func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color("0f1418")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var title := Label.new()
	title.name = "Title"
	title.text = "МЕРИДИАН-7\n\nКаркас Godot готов.\nСледующий шаг — изометрическая сетка боя."
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(title)
