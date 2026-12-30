extends "res://tests/test_case.gd"

const DialogueCore := preload("res://scripts/core/dialogue_rules.gd")
const SkillCore := preload("res://scripts/core/skill_check.gd")
const CharacterCore := preload("res://scripts/core/character_rules.gd")
const RU_PATH := "res://loc/ru.json"


func _ru_data() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RU_PATH))
	if parsed is Dictionary:
		return parsed
	return {}


func test_outcome_name_and_check_result_map_all_outcomes() -> void:
	eq(DialogueCore.outcome_name(SkillCore.Outcome.CRITICAL_FAILURE), "critical_failure", "крит. провал — имя")
	eq(DialogueCore.outcome_name(SkillCore.Outcome.FAILURE), "failure", "провал — имя")
	eq(DialogueCore.outcome_name(SkillCore.Outcome.SUCCESS), "success", "успех — имя")
	eq(DialogueCore.outcome_name(SkillCore.Outcome.CRITICAL_SUCCESS), "critical_success", "крит. успех — имя")
	eq(DialogueCore.outcome_name(999), "failure", "неизвестный исход → failure")

	var mapped: Dictionary = DialogueCore.check_result({
		"success": true,
		"outcome": SkillCore.Outcome.CRITICAL_SUCCESS,
		"total": 25,
		"die": 20,
		"difficulty": 12,
		"critical": true,
		"primary": &"firearms",
	})
	eq(mapped.size(), 5, "в сводке моста ровно 5 полей")
	eq(mapped.get("success", false), true, "success")
	eq(mapped.get("outcome", ""), "critical_success", "outcome — строковое имя")
	eq(mapped.get("total", 0), 25, "total")
	eq(mapped.get("die", 0), 20, "die")
	eq(mapped.get("difficulty", 0), 12, "difficulty")

	var empty: Dictionary = DialogueCore.check_result({})
	eq(empty.get("success", true), false, "пустой результат → success=false")
	eq(empty.get("outcome", ""), "failure", "пустой результат → failure")
	eq(empty.get("total", -1), 0, "пустой результат → total=0")
	eq(empty.get("die", -1), 0, "пустой результат → die=0")
	eq(empty.get("difficulty", -1), 0, "пустой результат → difficulty=0")


func test_check_label_keys_cover_all_skills_and_attributes() -> void:
	var ru: Dictionary = _ru_data()
	for skill in CharacterCore.SKILLS:
		var skill_key: StringName = DialogueCore.check_label_key(StringName(skill))
		eq(skill_key, StringName("ui.skill.%s" % skill), "ключ названия навыка %s" % skill)
		expect(ru.has(String(skill_key)), "ключ %s есть в loc/ru.json" % skill_key)
	for attribute in CharacterCore.ATTRIBUTES:
		var attr_key: StringName = DialogueCore.check_label_key(StringName(attribute))
		eq(attr_key, StringName("ui.attribute.%s.short" % attribute), "краткий ключ характеристики %s" % attribute)
		expect(ru.has(String(attr_key)), "ключ %s есть в loc/ru.json" % attr_key)
	eq(DialogueCore.check_label_key(&"unknown"), &"", "неизвестный показатель не имеет ключа")
	expect(ru.has("check.tag"), "ключ тега проверки есть в loc/ru.json")


func test_default_state_is_json_serializable_and_isolated() -> void:
	var state: Dictionary = DialogueCore.default_state()
	eq(state.get("xp", -1), 0, "начальный XP = 0")
	expect(state.get("flags", null) is Dictionary and (state["flags"] as Dictionary).is_empty(), "флаги пусты")
	expect(state.get("items", null) is Array and (state["items"] as Array).is_empty(), "предметы пусты")
	expect(state.get("attitude", null) is Dictionary and (state["attitude"] as Dictionary).is_empty(), "отношение пусто")
	var actor: Variant = state.get("actor", null)
	expect(actor is Dictionary, "actor — словарь")
	if actor is Dictionary:
		eq((actor as Dictionary).get("preset", "?"), "", "пресет пуст")
		expect((actor as Dictionary).get("attributes", null) is Dictionary, "attributes — словарь")
		expect((actor as Dictionary).get("skills", null) is Dictionary, "skills — словарь")
		expect((actor as Dictionary).get("perks", null) is Array, "perks — массив")

	var parsed: Variant = JSON.parse_string(JSON.stringify(state))
	expect(parsed is Dictionary, "state сериализуется в JSON")
	(state["flags"] as Dictionary)["mutated"] = true
	(state["items"] as Array).append("item_mutated")
	expect((DialogueCore.default_state()["flags"] as Dictionary).is_empty(), "новый default_state не делит flags")
	expect((DialogueCore.default_state()["items"] as Array).is_empty(), "новый default_state не делит items")


func test_apply_effects_grants_flags_items_xp_attitude_without_mutating() -> void:
	var state: Dictionary = DialogueCore.default_state()
	var effects: Dictionary = {
		"flag": "met_watcher",
		"flags": ["found_log", "", 42],
		"item": "item_medkit",
		"items": ["item_keycard", "", null],
		"xp": 10,
		"attitude": {"pastva": 1, "station": 2},
	}
	var next: Dictionary = DialogueCore.apply_effects(state, effects)

	var flags: Dictionary = next.get("flags", {})
	eq(flags.size(), 2, "только валидные флаги")
	eq(flags.get("met_watcher", false), true, "флаг из flag")
	eq(flags.get("found_log", false), true, "флаг из flags")
	var items: Array = next.get("items", [])
	eq(items.size(), 2, "только валидные предметы")
	eq(items[0], "item_medkit", "предмет из item")
	eq(items[1], "item_keycard", "предмет из items")
	eq(next.get("xp", -1), 10, "XP прибавлен")
	var attitude: Dictionary = next.get("attitude", {})
	eq(attitude.get("pastva", 0), 1, "отношение pastva")
	eq(attitude.get("station", 0), 2, "отношение station")

	expect((state["flags"] as Dictionary).is_empty(), "исходное состояние не мутировано (flags)")
	expect((state["items"] as Array).is_empty(), "исходное состояние не мутировано (items)")
	eq(state.get("xp", -1), 0, "исходное состояние не мутировано (xp)")
	expect((state["attitude"] as Dictionary).is_empty(), "исходное состояние не мутировано (attitude)")

	var clamped: Dictionary = DialogueCore.apply_effects(next, {"xp": -100})
	eq(clamped.get("xp", -1), 0, "XP не уходит ниже нуля")
	eq((clamped["flags"] as Dictionary).get("met_watcher", false), true, "прошлые флаги сохраняются")
	eq(clamped.get("items", []).size(), 2, "прошлые предметы сохраняются")

	var broken: Dictionary = DialogueCore.apply_effects({}, {
		"flag": 5,
		"flags": "nope",
		"item": [],
		"items": [1, ""],
		"xp": "10",
		"attitude": {"pastva": "много", 7: 1, "": 3},
	})
	expect(broken.get("flags", {}).is_empty(), "некорректные флаги игнорируются")
	expect(broken.get("items", []).is_empty(), "некорректные предметы игнорируются")
	eq(broken.get("xp", 0), 0, "некорректный XP игнорируется")
	expect(broken.get("attitude", {}).is_empty(), "некорректное отношение игнорируется")


func test_reward_from_scene_data_reads_only_valid_rewards() -> void:
	var data: Dictionary = {"rewards": {"r1": {"flag": "f", "xp": 5}}}
	var reward: Dictionary = DialogueCore.reward_from_scene_data(data, &"r1")
	eq(reward.get("flag", ""), "f", "флаг награды")
	eq(reward.get("xp", 0), 5, "XP награды")
	reward["flag"] = "changed"
	var rewards: Dictionary = data["rewards"]
	var original: Dictionary = rewards["r1"]
	eq(original.get("flag", ""), "f", "копия награды не мутирует данные сцены")

	expect(DialogueCore.reward_from_scene_data(data, &"missing").is_empty(), "неизвестная награда → пусто")
	expect(DialogueCore.reward_from_scene_data(null, &"r1").is_empty(), "нет данных → пусто")
	expect(DialogueCore.reward_from_scene_data([], &"r1").is_empty(), "данные-массив → пусто")
	expect(DialogueCore.reward_from_scene_data({"rewards": []}, &"r1").is_empty(), "rewards не словарь → пусто")
	expect(DialogueCore.reward_from_scene_data({"rewards": {"r2": "bad"}}, &"r2").is_empty(), "награда не словарь → пусто")
