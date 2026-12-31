extends "res://tests/test_case.gd"

const Rules := preload("res://scripts/core/character_rules.gd")
const PRESETS_PATH := "res://data/characters/presets.json"
const PERKS_DIR := "res://data/perks"

var _presets: Dictionary = {}
var _perks: Dictionary = {}


func _presets_data() -> Dictionary:
	if _presets.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_PATH))
		if parsed is Dictionary:
			_presets = parsed
	return _presets


func _perks_data() -> Dictionary:
	if _perks.is_empty():
		for perk_id in Rules.PERK_IDS:
			var path: String = "%s/%s.json" % [PERKS_DIR, perk_id]
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary:
				_perks[perk_id] = parsed
	return _perks


func _valid_attributes() -> Dictionary:
	return {"intellect": 6, "agility": 3, "strength": 3, "charisma": 3, "luck": 3}


func test_character_constants_and_starting_attributes() -> void:
	eq(Rules.ATTRIBUTES, ["intellect", "agility", "strength", "charisma", "luck"], "5 характеристик")
	eq(Rules.SKILLS.size(), 8, "8 навыков")
	for skill in ["firearms", "melee", "throwing", "explosives", "mechanics", "stealth", "persuasion", "perception"]:
		expect(Rules.SKILLS.has(skill), "навык %s есть в списке" % skill)
	eq(Rules.PRESET_IDS, ["preset_admin", "preset_mechanic", "preset_soldier"], "3 пресета")
	eq(Rules.PERK_IDS.size(), 7, "7 перков")
	eq(Rules.ATTRIBUTE_BASE, 2, "база характеристик 2")
	eq(Rules.ATTRIBUTE_POOL, 8, "пул очков 8")
	eq(Rules.ATTRIBUTE_MIN, 1, "минимум 1")
	eq(Rules.ATTRIBUTE_MAX, 6, "максимум 6")
	eq(Rules.ATTRIBUTE_TOTAL, 18, "сумма 18")

	var start: Dictionary = Rules.starting_attributes()
	eq(start.size(), 5, "старт содержит 5 характеристик")
	var total: int = 0
	for attribute in Rules.ATTRIBUTES:
		eq(start[attribute], 2, "старт %s = 2" % attribute)
		total += int(start[attribute])
	eq(total, 10, "стартовая сумма 10")
	eq(total + Rules.ATTRIBUTE_POOL, Rules.ATTRIBUTE_TOTAL, "старт + пул = 18")


func test_validate_attributes_accepts_valid_distributions() -> void:
	eq(Rules.validate_attributes(_valid_attributes()).is_empty(), true, "6/3/3/3/3 валидно")
	var spread: Dictionary = {"intellect": 6, "agility": 6, "strength": 2, "charisma": 2, "luck": 2}
	eq(Rules.validate_attributes(spread).is_empty(), true, "6/6/2/2/2 валидно")
	var minimum: Dictionary = {"intellect": 6, "agility": 6, "strength": 1, "charisma": 3, "luck": 2}
	eq(Rules.validate_attributes(minimum).is_empty(), true, "снижение до 1 и сумма 18 валидно")


func test_validate_attributes_rejects_bad_range_and_total() -> void:
	var over: Dictionary = {"intellect": 7, "agility": 2, "strength": 3, "charisma": 3, "luck": 3}
	var over_errors: Array[String] = Rules.validate_attributes(over)
	expect(over_errors.has("attribute_range:intellect"), "7 вне диапазона 1–6")
	expect(not over_errors.has("attribute_total:18"), "сумма 18 сходится, ошибка только диапазона")

	var under: Dictionary = {"intellect": 0, "agility": 4, "strength": 4, "charisma": 5, "luck": 5}
	var under_errors: Array[String] = Rules.validate_attributes(under)
	expect(under_errors.has("attribute_range:intellect"), "0 вне диапазона 1–6")

	var low_total: Dictionary = {"intellect": 3, "agility": 3, "strength": 3, "charisma": 3, "luck": 3}
	var low_errors: Array[String] = Rules.validate_attributes(low_total)
	expect(low_errors.has("attribute_total:15"), "сумма 15 меньше 18")
	eq(low_errors.size(), 1, "только ошибка суммы")


func test_validate_attributes_rejects_missing_unknown_and_wrong_type() -> void:
	var missing: Dictionary = _valid_attributes()
	missing.erase("luck")
	var missing_errors: Array[String] = Rules.validate_attributes(missing)
	expect(missing_errors.has("attribute_missing:luck"), "нехватка luck — ошибка")
	expect(missing_errors.has("attribute_total:15"), "сумма без luck — 15")

	var extra: Dictionary = _valid_attributes()
	extra["speed"] = 2
	expect(Rules.validate_attributes(extra).has("attribute_unknown:speed"), "неизвестная характеристика — ошибка")

	var wrong_type: Dictionary = _valid_attributes()
	wrong_type["luck"] = "3"
	var type_errors: Array[String] = Rules.validate_attributes(wrong_type)
	expect(type_errors.has("attribute_type:luck"), "строка вместо числа — ошибка")


func test_presets_data_matches_gdd() -> void:
	var presets: Dictionary = _presets_data()
	eq(presets.size(), 3, "ровно 3 пресета в presets.json")
	for preset_id in Rules.PRESET_IDS:
		expect(presets.has(preset_id), "пресет %s есть в данных" % preset_id)
		var preset: Dictionary = presets.get(preset_id, {})
		expect(not String(preset.get("name_key", "")).is_empty(), "%s: есть name_key" % preset_id)
		var skills: Variant = preset.get("skills", {})
		expect(skills is Dictionary, "%s: skills — словарь" % preset_id)
		if skills is Dictionary:
			for skill in skills.keys():
				expect(Rules.SKILLS.has(String(skill)), "%s: навык %s известен" % [preset_id, skill])

	var admin: Dictionary = presets.get("preset_admin", {})
	eq(int(admin.get("perk_points", -1)), 2, "preset_admin: 2 очка перков")
	var admin_skills: Dictionary = admin.get("skills", {})
	eq(admin_skills.size(), 3, "preset_admin: 3 навыка")
	eq(int(admin_skills.get("persuasion", 0)), 3, "preset_admin: persuasion 3")
	eq(int(admin_skills.get("perception", 0)), 2, "preset_admin: perception 2")
	eq(int(admin_skills.get("firearms", 0)), 1, "preset_admin: firearms 1")
	var admin_gear: Dictionary = admin.get("equipment", {})
	eq(int(admin_gear.get("wpn_pistol", 0)), 1, "preset_admin: пистолет")
	eq(int(admin_gear.get("item_medkit", 0)), 2, "preset_admin: 2 аптечки")
	eq(int(admin_gear.get("item_grenade", 0)), 1, "preset_admin: 1 граната")

	var mechanic: Dictionary = presets.get("preset_mechanic", {})
	eq(int(mechanic.get("perk_points", -1)), 1, "preset_mechanic: 1 очко перков")
	var mechanic_skills: Dictionary = mechanic.get("skills", {})
	eq(mechanic_skills.size(), 3, "preset_mechanic: 3 навыка")
	eq(int(mechanic_skills.get("mechanics", 0)), 3, "preset_mechanic: mechanics 3")
	eq(int(mechanic_skills.get("firearms", 0)), 2, "preset_mechanic: firearms 2")
	eq(int(mechanic_skills.get("explosives", 0)), 1, "preset_mechanic: explosives 1")
	var mechanic_gear: Dictionary = mechanic.get("equipment", {})
	eq(int(mechanic_gear.get("wpn_carbine", 0)), 1, "preset_mechanic: карабин")
	eq(int(mechanic_gear.get("item_tools", 0)), 1, "preset_mechanic: инструменты")
	eq(int(mechanic_gear.get("item_grenade", 0)), 1, "preset_mechanic: 1 граната")
	eq(int(mechanic_gear.get("item_medkit", 0)), 1, "preset_mechanic: 1 аптечка")

	var soldier: Dictionary = presets.get("preset_soldier", {})
	eq(int(soldier.get("perk_points", -1)), 0, "preset_soldier: 0 очков перков")
	var soldier_skills: Dictionary = soldier.get("skills", {})
	eq(soldier_skills.size(), 3, "preset_soldier: 3 навыка")
	eq(int(soldier_skills.get("firearms", 0)), 3, "preset_soldier: firearms 3")
	eq(int(soldier_skills.get("melee", 0)), 2, "preset_soldier: melee 2")
	eq(int(soldier_skills.get("throwing", 0)), 2, "preset_soldier: throwing 2")
	var soldier_gear: Dictionary = soldier.get("equipment", {})
	eq(int(soldier_gear.get("wpn_carbine", 0)), 1, "preset_soldier: карабин")
	eq(int(soldier_gear.get("item_grenade", 0)), 2, "preset_soldier: 2 гранаты")
	eq(int(soldier_gear.get("item_medkit", 0)), 1, "preset_soldier: 1 аптечка")


func test_perks_data_matches_gdd() -> void:
	var perks: Dictionary = _perks_data()
	eq(perks.size(), 7, "7 файлов перков")
	for perk_id in Rules.PERK_IDS:
		var def: Dictionary = perks.get(perk_id, {})
		expect(not def.is_empty(), "перк %s загружен" % perk_id)
		eq(String(def.get("id", "")), perk_id, "id совпадает с файлом: %s" % perk_id)
		expect(not String(def.get("name_key", "")).is_empty(), "%s: name_key" % perk_id)
		expect(not String(def.get("description_key", "")).is_empty(), "%s: description_key" % perk_id)

	var lucky: Dictionary = perks.get("lucky", {})
	eq(int(lucky.get("cost", 0)), 2, "lucky: цена 2")
	eq(bool(lucky.get("negative", true)), false, "lucky: положительный")
	var lucky_effects: Dictionary = lucky.get("effects", {})
	eq(int(lucky_effects.get("roll_modifier", 0)), 1, "lucky: +1 к броску")
	eq(int(lucky_effects.get("crit_fail_max", -1)), 0, "lucky: crit_fail_max 0")

	var unlucky: Dictionary = perks.get("unlucky", {})
	eq(int(unlucky.get("cost", 0)), -1, "unlucky: цена −1")
	eq(bool(unlucky.get("negative", false)), true, "unlucky: негативный")
	var unlucky_effects: Dictionary = unlucky.get("effects", {})
	eq(int(unlucky_effects.get("roll_modifier", 0)), -1, "unlucky: −1 к броску")
	eq(int(unlucky_effects.get("crit_fail_max", -1)), 2, "unlucky: crit_fail_max 2")

	var strong: Dictionary = perks.get("strong", {})
	eq(int(strong.get("cost", 0)), 1, "strong: цена 1")
	var strong_effects: Dictionary = strong.get("effects", {})
	eq(int(strong_effects.get("check_modifiers", {}).get("strength", 0)), 2, "strong: +2 к СИЛ")
	eq(int(strong_effects.get("melee_damage", 0)), 1, "strong: +1 к урону ближнего боя")

	var weak: Dictionary = perks.get("weak", {})
	eq(int(weak.get("cost", 0)), -1, "weak: цена −1")
	eq(bool(weak.get("negative", false)), true, "weak: негативный")
	var weak_effects: Dictionary = weak.get("effects", {})
	eq(int(weak_effects.get("check_modifiers", {}).get("strength", 0)), -2, "weak: −2 к СИЛ")
	eq(int(weak_effects.get("melee_damage", 0)), -1, "weak: −1 к урону ближнего боя")

	var tough: Dictionary = perks.get("tough", {})
	eq(int(tough.get("cost", 0)), 1, "tough: цена 1")
	eq(int(tough.get("effects", {}).get("max_hp", 0)), 3, "tough: +3 к максимуму HP")

	var observant: Dictionary = perks.get("observant", {})
	eq(int(observant.get("cost", 0)), 1, "observant: цена 1")
	eq(int(observant.get("effects", {}).get("check_modifiers", {}).get("perception", 0)), 2, "observant: +2 к perception")

	var silver: Dictionary = perks.get("silver_tongue", {})
	eq(int(silver.get("cost", 0)), 1, "silver_tongue: цена 1")
	eq(int(silver.get("effects", {}).get("check_modifiers", {}).get("persuasion", 0)), 2, "silver_tongue: +2 к persuasion")


func test_validate_build_accepts_valid_perk_sets() -> void:
	var presets: Dictionary = _presets_data()
	var perks: Dictionary = _perks_data()
	eq(Rules.validate_build({"preset": "preset_admin", "perks": ["lucky"]}, presets, perks).is_empty(), true, "admin: lucky за 2 очка")
	eq(Rules.validate_build({"preset": "preset_admin", "perks": ["observant", "tough"]}, presets, perks).is_empty(), true, "admin: два перка по 1")
	eq(Rules.validate_build({"preset": "preset_admin", "perks": ["observant"]}, presets, perks).is_empty(), true, "admin: неиспользованное очко сгорает")
	eq(Rules.validate_build({"preset": "preset_mechanic", "perks": ["silver_tongue"]}, presets, perks).is_empty(), true, "mechanic: 1 очко")
	eq(Rules.validate_build({"preset": "preset_mechanic", "perks": []}, presets, perks).is_empty(), true, "mechanic: очко сгорает")
	eq(Rules.validate_build({"preset": "preset_soldier", "perks": []}, presets, perks).is_empty(), true, "soldier: без перков")
	eq(Rules.validate_build({"preset": "preset_soldier", "perks": ["weak", "tough"]}, presets, perks).is_empty(), true, "soldier: негативный перк даёт очко на tough")
	eq(Rules.validate_build({"preset": "preset_admin", "perks": ["weak", "strong"]}, presets, perks).has("perk_exclusive:strong/weak"), true, "сильный/слабый несовместимы")


func test_validate_build_rejects_over_budget_and_negative_limit() -> void:
	var presets: Dictionary = _presets_data()
	var perks: Dictionary = _perks_data()
	var over: Array[String] = Rules.validate_build({"preset": "preset_admin", "perks": ["lucky", "strong"]}, presets, perks)
	expect(over.has("perk_points_exceeded:3/2"), "admin: 3 очка при пуле 2")
	var mechanic_over: Array[String] = Rules.validate_build({"preset": "preset_mechanic", "perks": ["lucky"]}, presets, perks)
	expect(mechanic_over.has("perk_points_exceeded:2/1"), "mechanic: lucky за 2 при пуле 1")
	var soldier_over: Array[String] = Rules.validate_build({"preset": "preset_soldier", "perks": ["weak", "tough", "observant"]}, presets, perks)
	expect(soldier_over.has("perk_points_exceeded:1/0"), "soldier: −1 + 1 + 1 = 1 при пуле 0")

	var two_negatives: Array[String] = Rules.validate_build({"preset": "preset_admin", "perks": ["unlucky", "weak"]}, presets, perks)
	expect(two_negatives.has("perk_negative_limit"), "не более одного негативного перка")
	expect(not two_negatives.has("perk_points_exceeded:-2/2"), "два негативных не нарушают бюджет")

	var lucky_unlucky: Array[String] = Rules.validate_build({"preset": "preset_admin", "perks": ["lucky", "unlucky"]}, presets, perks)
	expect(lucky_unlucky.has("perk_exclusive:lucky/unlucky"), "lucky/unlucky взаимоисключающие")


func test_validate_build_rejects_bad_preset_unknown_duplicate_and_shape() -> void:
	var presets: Dictionary = _presets_data()
	var perks: Dictionary = _perks_data()
	var bad_preset: Array[String] = Rules.validate_build({"preset": "preset_ghost", "perks": []}, presets, perks)
	expect(bad_preset.has("preset_unknown:preset_ghost"), "неизвестный пресет")
	var missing_preset: Array[String] = Rules.validate_build({"perks": []}, presets, perks)
	expect(missing_preset.has("preset_unknown:"), "пустой пресет")

	var duplicate: Array[String] = Rules.validate_build({"preset": "preset_admin", "perks": ["tough", "tough"]}, presets, perks)
	expect(duplicate.has("perk_duplicate:tough"), "дубликат перка запрещён")
	var unknown: Array[String] = Rules.validate_build({"preset": "preset_admin", "perks": ["flight"]}, presets, perks)
	expect(unknown.has("perk_unknown:flight"), "неизвестный перк")
	var bad_shape: Array[String] = Rules.validate_build({"preset": "preset_admin", "perks": "lucky"}, presets, perks)
	expect(bad_shape.has("perks_missing"), "perks должен быть массивом")


func test_build_check_profile_covers_all_perk_effects() -> void:
	var perks: Dictionary = _perks_data()
	var plain: Dictionary = Rules.build_check_profile({"perks": []}, &"firearms", &"", 0, perks)
	eq(plain["modifier"], 0, "без перков модификатор 0")
	eq(plain["crit_fail_max"], 1, "обычный crit_fail_max = 1")

	var lucky: Dictionary = Rules.build_check_profile({"perks": ["lucky"]}, &"firearms", &"", 0, perks)
	eq(lucky["modifier"], 1, "lucky: +1")
	eq(lucky["crit_fail_max"], 0, "lucky: crit_fail_max 0")

	var unlucky: Dictionary = Rules.build_check_profile({"perks": ["unlucky"]}, &"firearms", &"", 0, perks)
	eq(unlucky["modifier"], -1, "unlucky: −1")
	eq(unlucky["crit_fail_max"], 2, "unlucky: crit_fail_max 2")

	var observant: Dictionary = Rules.build_check_profile({"perks": ["observant"]}, &"perception", &"", 0, perks)
	eq(observant["modifier"], 2, "observant: +2 к perception")
	var observant_other: Dictionary = Rules.build_check_profile({"perks": ["observant"]}, &"firearms", &"", 0, perks)
	eq(observant_other["modifier"], 0, "observant не влияет на firearms")
	var observant_secondary: Dictionary = Rules.build_check_profile({"perks": ["observant"]}, &"stealth", &"perception", 0, perks)
	eq(observant_secondary["modifier"], 2, "observant срабатывает как вторичный perception")
	var observant_twice: Dictionary = Rules.build_check_profile({"perks": ["observant"]}, &"perception", &"perception", 0, perks)
	eq(observant_twice["modifier"], 2, "observant не суммируется дважды")

	var silver: Dictionary = Rules.build_check_profile({"perks": ["silver_tongue"]}, &"persuasion", &"", 0, perks)
	eq(silver["modifier"], 2, "silver_tongue: +2 к persuasion")
	var silver_other: Dictionary = Rules.build_check_profile({"perks": ["silver_tongue"]}, &"perception", &"", 0, perks)
	eq(silver_other["modifier"], 0, "silver_tongue не влияет на perception")

	var strong: Dictionary = Rules.build_check_profile({"perks": ["strong"]}, &"strength", &"", 0, perks)
	eq(strong["modifier"], 2, "strong: +2 к проверке СИЛ")
	var strong_other: Dictionary = Rules.build_check_profile({"perks": ["strong"]}, &"agility", &"", 0, perks)
	eq(strong_other["modifier"], 0, "strong не влияет на ЛВК")

	var weak: Dictionary = Rules.build_check_profile({"perks": ["weak"]}, &"strength", &"", 0, perks)
	eq(weak["modifier"], -2, "weak: −2 к проверке СИЛ")
	var weak_other: Dictionary = Rules.build_check_profile({"perks": ["weak"]}, &"charisma", &"", 0, perks)
	eq(weak_other["modifier"], 0, "weak не влияет на ХАР")

	var combo: Dictionary = Rules.build_check_profile({"perks": ["lucky", "observant"]}, &"perception", &"", -2, perks)
	eq(combo["modifier"], 1, "lucky +1, observant +2, ситуативный −2")
	eq(combo["crit_fail_max"], 0, "lucky сохраняет crit_fail_max 0 при ситуативном модификаторе")


func test_effective_attribute_includes_perk_modifiers_without_roll_modifiers() -> void:
	var perks: Dictionary = _perks_data()
	var base: Dictionary = {"attributes": {"strength": 3, "agility": 2}, "perks": []}
	eq(Rules.effective_attribute(base, &"strength", perks), 3, "без перков СИЛ = 3")
	eq(Rules.effective_attribute(base, &"agility", perks), 2, "без перков ЛВК = 2")
	var strong: Dictionary = {"attributes": {"strength": 3}, "perks": ["strong"]}
	eq(Rules.effective_attribute(strong, &"strength", perks), 5, "strong: СИЛ 3 + 2 = 5")
	eq(Rules.effective_attribute(strong, &"agility", perks), 0, "strong не меняет ЛВК")
	var weak: Dictionary = {"attributes": {"strength": 3}, "perks": ["weak"]}
	eq(Rules.effective_attribute(weak, &"strength", perks), 1, "weak: СИЛ 3 − 2 = 1")
	var lucky: Dictionary = {"attributes": {"strength": 3}, "perks": ["lucky"]}
	eq(Rules.effective_attribute(lucky, &"strength", perks), 3, "lucky не меняет сам показатель")
	var unlucky_weak: Dictionary = {"attributes": {"strength": 3, "agility": 2}, "perks": ["unlucky", "weak"]}
	eq(Rules.effective_attribute(unlucky_weak, &"strength", perks), 1, "unlucky не меняет СИЛ, weak меняет")
	eq(Rules.effective_attribute(unlucky_weak, &"agility", perks), 2, "перки не меняют ЛВК")
	eq(Rules.effective_attribute(base, &"", perks), 0, "пустой ключ → 0")


func test_tough_hp_and_melee_damage_perks() -> void:
	var perks: Dictionary = _perks_data()
	eq(Rules.max_hp(10, {"perks": []}, perks), 10, "без tough HP = 10")
	eq(Rules.max_hp(10, {"perks": ["tough"]}, perks), 13, "tough: +3 HP")

	eq(Rules.melee_damage(4, {"perks": []}, perks), 4, "без перков урон 4")
	eq(Rules.melee_damage(4, {"perks": ["strong"]}, perks), 5, "strong: +1 к урону")
	eq(Rules.melee_damage(4, {"perks": ["weak"]}, perks), 3, "weak: −1 к урону")
	eq(Rules.melee_damage(1, {"perks": ["weak"]}, perks), 1, "weak не опускает урон ниже 1")
