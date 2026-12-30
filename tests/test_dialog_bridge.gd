extends "res://tests/test_case.gd"

const SkillCore := preload("res://scripts/core/skill_check.gd")
const DialogueCore := preload("res://scripts/core/dialogue_rules.gd")
const GameScript := preload("res://scripts/autoload/game.gd")


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func _game() -> Node:
	return _root().get_node("Game")


func _bridge() -> Node:
	return _root().get_node("DialogBridge")


func _actor() -> Dictionary:
	return {
		"preset": "preset_mechanic",
		"attributes": {
			"intellect": 3,
			"agility": 3,
			"strength": 3,
			"charisma": 4,
			"luck": 5,
		},
		"skills": {"mechanics": 3, "firearms": 2, "explosives": 1},
		"perks": [],
	}


func _first_die(seed_value: int) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	return SkillCore.roll_die(rng)


func _seed_for_first_die(target: int) -> int:
	for candidate in range(1, 20000):
		if _first_die(candidate) == target:
			return candidate
	expect(false, "не найден seed для первого d20 = %d" % target)
	return 1


func test_bridge_check_delegates_to_game_check_and_sets_last_result() -> void:
	var game: Node = _game()
	var bridge: Node = _bridge()
	var seed_value: int = 424242
	game.start_run(seed_value)
	game.set_actor(_actor())
	bridge.reset()
	expect(not bridge.last_success, "reset: last_success=false")
	eq(bridge.last_outcome, "", "reset: last_outcome пуст")
	eq(bridge.last_result.size(), 0, "reset: last_result пуст")

	var ref: RandomNumberGenerator = RandomNumberGenerator.new()
	ref.seed = seed_value
	var die: int = SkillCore.roll_die(ref)
	var result: Dictionary = bridge.check(&"mechanics", 12)
	eq(result.size(), 5, "результат моста — 5 полей")
	eq(result.get("die", 0), die, "мост берёт бросок из Game.rng")
	eq(result.get("total", 0), die + 3, "навык mechanics 3 из Game.state.actor")
	eq(result.get("difficulty", 0), 12, "сложность передана")
	var raw: Dictionary = SkillCore.resolve(die, 3, 0, 12)
	eq(result.get("success", false), bool(raw["success"]), "успех по SkillCheck.resolve")
	var expected_outcome: String = DialogueCore.outcome_name(int(raw["outcome"]))
	eq(result.get("outcome", ""), expected_outcome, "исход — строковое имя")

	eq(bridge.last_success, bool(raw["success"]), "last_success синхронизирован")
	eq(bridge.last_outcome, expected_outcome, "last_outcome синхронизирован")
	eq(bridge.last_total, int(result["total"]), "last_total синхронизирован")
	eq(bridge.last_die, die, "last_die синхронизирован")
	eq(bridge.last_difficulty, 12, "last_difficulty синхронизирован")
	eq(bridge.last_result.get("total", -1), int(result["total"]), "last_result синхронизирован")

	var die2: int = SkillCore.roll_die(ref)
	var combined: Dictionary = bridge.check(&"mechanics", 14, &"firearms", -2)
	eq(combined.get("die", 0), die2, "второй бросок идёт из того же Game.rng")
	eq(combined.get("total", 0), die2 + 3 + floori(2 / 2.0) - 2, "secondary и extra_modifier переданы")
	eq(combined.get("difficulty", 0), 14, "новая сложность передана")

	bridge.reset()
	eq(bridge.last_result.size(), 0, "reset очищает last_result")
	eq(bridge.last_success, false, "reset очищает last_success")
	eq(bridge.last_outcome, "", "reset очищает last_outcome")
	eq(bridge.last_total, 0, "reset очищает last_total")
	eq(bridge.last_die, 0, "reset очищает last_die")
	eq(bridge.last_difficulty, 0, "reset очищает last_difficulty")


func test_bridge_exposes_all_four_outcomes_for_branching() -> void:
	var game: Node = _game()
	var bridge: Node = _bridge()
	var cases: Array = [
		[1, "critical_failure", false],
		[5, "failure", false],
		[15, "success", true],
		[20, "critical_success", true],
	]
	for case_item in cases:
		var target_die: int = int(case_item[0])
		var expected_outcome: String = String(case_item[1])
		var expected_success: bool = bool(case_item[2])
		game.start_run(_seed_for_first_die(target_die))
		game.set_actor({})
		bridge.reset()
		var result: Dictionary = bridge.check(&"firearms", 10)
		eq(result.get("die", 0), target_die, "seed даёт d20=%d" % target_die)
		eq(result.get("outcome", ""), expected_outcome, "d20=%d → %s" % [target_die, expected_outcome])
		eq(result.get("success", not expected_success), expected_success, "success для d20=%d" % target_die)
		eq(bridge.last_outcome, expected_outcome, "last_outcome для d20=%d" % target_die)
		eq(bridge.last_success, expected_success, "last_success для d20=%d" % target_die)


func test_bridge_check_tag_and_choice_text() -> void:
	var game: Node = _game()
	var bridge: Node = _bridge()
	game.start_run(20260)
	game.set_actor(_actor())
	eq(bridge.check_tag(&"mechanics", 12), "[Механика 3|12]", "тег проверки навыка")
	eq(bridge.check_tag(&"charisma", 12), "[ХАР 4|12]", "тег проверки характеристики")
	eq(
		bridge.check_choice(&"dlg.check_demo.choice.mechanics", &"mechanics", 12),
		"[Механика 3|12] Вскрыть замок шкафа.",
		"вариант с проверкой навыка"
	)
	eq(
		bridge.check_choice(&"dlg.check_demo.choice.charisma", &"charisma", 12),
		"[ХАР 4|12] Сказать, что ищешь своих.",
		"вариант с проверкой характеристики"
	)
	eq(bridge.check_tag(&"unknown_skill", 8), "[? 0|8]", "неизвестный показатель: значение 0 и нейтральная метка")


func test_bridge_scene_path_validates_scene_ids() -> void:
	var bridge: Node = _bridge()
	eq(
		bridge.scene_path(&"dlg_check_demo"),
		"res://dialogs/dlg_check_demo.dtl",
		"корректный id сцены → путь к таймлайну"
	)
	eq(bridge.scene_path(&"../dlg_check_demo"), "", "id с путём отклоняется")
	eq(bridge.scene_path(&""), "", "пустой id отклоняется")
	eq(bridge.scene_path(&"dlg missing"), "", "id с пробелом отклоняется")


func test_game_apply_reward_uses_scene_data_and_updates_state() -> void:
	var game: Variant = GameScript.new()
	game.start_run(123)
	game.set_actor(_actor())
	var changed: Array[int] = []
	var granted: Array = []
	game.state_changed.connect(func() -> void: changed.append(1))
	game.reward_granted.connect(
		func(scene_id: StringName, reward_id: StringName) -> void:
			granted.append([scene_id, reward_id])
	)

	expect(not game.has_flag(&"dlg_check_demo_log_read"), "до награды флаг не установлен")
	expect(game.apply_reward(&"dlg_check_demo", &"skill_success"), "награда skill_success выдаётся")
	expect(game.has_flag(&"dlg_check_demo_log_read"), "флаг skill_success установлен")
	eq(game.state.get("xp", -1), 10, "XP skill_success")
	eq(game.attitude(&"pastva"), 1, "отношение паствы skill_success")

	expect(game.apply_reward(&"dlg_check_demo", &"attr_success"), "награда attr_success выдаётся")
	eq(game.state.get("xp", -1), 15, "XP суммируется")
	expect(game.has_flag(&"dlg_check_demo_rumor_known"), "флаг attr_success установлен")
	expect(not game.has_flag(&"dlg_check_demo_attr_failed"), "чужие флаги не установлены")

	var before: Dictionary = game.state.duplicate(true)
	var changed_before: int = changed.size()
	expect(not game.apply_reward(&"dlg_check_demo", &"no_such_reward"), "неизвестная награда отклоняется")
	expect(not game.apply_reward(&"../dlg_check_demo", &"skill_success"), "некорректный id сцены отклоняется")
	expect(not game.apply_reward(&"dlg_missing_scene", &"skill_success"), "отсутствующий файл награды отклоняется")
	eq(game.state.get("xp", -1), int(before.get("xp", -2)), "XP не меняется при ошибках")
	eq(
		(game.state["flags"] as Dictionary).size(),
		(before["flags"] as Dictionary).size(),
		"флаги не меняются при ошибках"
	)
	eq(changed.size(), changed_before, "state_changed не шлётся при ошибке")

	eq(changed.size(), 2, "state_changed по каждой выданной награде")
	eq(granted.size(), 2, "reward_granted по каждой выданной награде")
	eq(granted[0][0], &"dlg_check_demo", "reward_granted: scene_id")
	eq(granted[0][1], &"skill_success", "reward_granted: первый reward_id")
	eq(granted[1][1], &"attr_success", "reward_granted: второй reward_id")
	game.free()


func test_game_apply_reward_rejects_noop_reward() -> void:
	var game: Variant = GameScript.new()
	game.start_run(321)
	game.set_actor(_actor())
	var changed: Array[int] = []
	game.state_changed.connect(func() -> void: changed.append(1))
	expect(game.apply_reward(&"dlg_check_demo", &"attr_failure"), "флаговая награда выдаётся в первый раз")
	expect(not game.apply_reward(&"dlg_check_demo", &"attr_failure"), "повторная выдача не меняет состояние")
	eq(changed.size(), 1, "state_changed не шлётся для награды без изменений")
	game.free()


func test_demo_reward_scene_data_has_all_branches() -> void:
	var path: String = "res://dialogs/dlg_check_demo.json"
	expect(FileAccess.file_exists(path), "файл наград демо-сцены существует")
	expect(FileAccess.file_exists("res://dialogs/dlg_check_demo.dtl"), "таймлайн демо-сцены существует")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	expect(parsed is Dictionary, "JSON наград читается")
	if not (parsed is Dictionary):
		return
	var rewards: Variant = (parsed as Dictionary).get("rewards", null)
	expect(rewards is Dictionary, "rewards — словарь")
	if not (rewards is Dictionary):
		return
	for reward_id in ["skill_success", "skill_failure", "skill_critical_failure", "attr_success", "attr_failure"]:
		var reward: Variant = (rewards as Dictionary).get(reward_id, null)
		expect(reward is Dictionary, "есть награда %s" % reward_id)
		if reward is Dictionary:
			expect(not DialogueCore.reward_from_scene_data(parsed, StringName(reward_id)).is_empty(), "награда %s читается" % reward_id)
