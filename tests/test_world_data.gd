extends "res://tests/test_case.gd"

const Rules := preload("res://scripts/core/exploration_rules.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const GridCore := preload("res://scripts/core/grid_rules.gd")
const MAPS_DIR := "res://data/maps"
const RU_PATH := "res://loc/ru.json"
const EXPECTED_NEIGHBORS: Dictionary = {
	"loc_meridian7": ["loc_slag_fields"],
	"loc_slag_fields": ["loc_covenant_camp", "loc_meridian7"],
	"loc_covenant_camp": ["loc_scorpion_nest", "loc_slag_fields"],
	"loc_scorpion_nest": ["loc_covenant_camp"],
}


func _ru() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RU_PATH))
	return parsed if parsed is Dictionary else {}


func _direction_for_offset(offset: Vector2i) -> String:
	for direction in Rules.DIRECTION_OFFSETS.keys():
		if Rules.DIRECTION_OFFSETS[direction] == offset:
			return String(direction)
	return ""


func test_maps_directory_has_exactly_four_locations() -> void:
	var maps: Dictionary = WorldData.load_maps()
	eq(maps.size(), 4, "загружены все 4 локации")
	var dir: DirAccess = DirAccess.open(MAPS_DIR)
	expect(dir != null, "каталог data/maps открывается")
	if dir == null:
		return
	var files: PackedStringArray = PackedStringArray()
	for file_name in dir.get_files():
		if file_name.ends_with(".json"):
			files.append(file_name)
	files.sort()
	var expected: PackedStringArray = PackedStringArray()
	for location_id in WorldData.LOCATION_IDS:
		expected.append("%s.json" % location_id)
	expected.sort()
	eq(Array(files), Array(expected), "в data/maps ровно 4 JSON карт локаций")


func test_maps_are_valid_and_keys_exist_in_ru() -> void:
	var maps: Dictionary = WorldData.load_maps()
	var ru: Dictionary = _ru()
	for location_id in WorldData.LOCATION_IDS:
		var map_value: Variant = maps.get(location_id, {})
		expect(map_value is Dictionary and not (map_value as Dictionary).is_empty(), "карта %s загружена" % location_id)
		if not (map_value is Dictionary):
			continue
		var map: Dictionary = map_value
		eq(map.get("id", ""), location_id, "id карты совпадает с файлом")
		var name_key: String = String(map.get("name_key", ""))
		expect(not name_key.is_empty() and ru.has(name_key), "ключ названия %s в ru.json" % name_key)
		var spawn: Vector2i = map.get("spawn", GridCore.INVALID_CELL)
		expect(GridCore.in_bounds(spawn), "spawn карты %s в границах" % location_id)
		expect(not Rules.is_blocked(map, spawn), "spawn карты %s проходим" % location_id)
		var obstacles: Array = map.get("obstacles", [])
		expect(obstacles.size() > 0, "на карте %s есть препятствия" % location_id)
		for cell in obstacles:
			expect(cell is Vector2i and GridCore.in_bounds(cell), "препятствие %s в границах" % location_id)
		var reachable: Array[Vector2i] = Rules.reachable_cells(map, spawn)
		var reachable_set: Dictionary = {spawn: true}
		for cell in reachable:
			reachable_set[cell] = true
		var interactables: Array = map.get("interactables", [])
		expect(interactables.size() >= 1, "на карте %s есть интерактивные объекты" % location_id)
		var object_ids: Dictionary = {}
		for item_value in interactables:
			var item: Dictionary = item_value
			var object_id: String = String(item.get("id", ""))
			expect(not object_id.is_empty() and not object_ids.has(object_id), "уникальный id объекта %s" % object_id)
			object_ids[object_id] = true
			expect(Rules.OBJECT_KINDS.has(String(item.get("kind", ""))), "вид объекта %s допустим" % object_id)
			expect(Rules.ACTIONS.has(String(item.get("action", ""))), "действие объекта %s допустимо" % object_id)
			var label_key: String = String(item.get("label_key", ""))
			expect(ru.has(label_key), "ключ подписи %s есть в ru.json" % label_key)
			if item.has("text_key"):
				expect(ru.has(String(item.get("text_key", ""))), "ключ текста %s есть в ru.json" % String(item.get("text_key", "")))
			var cell: Vector2i = item.get("cell", GridCore.INVALID_CELL)
			expect(GridCore.in_bounds(cell), "клетка объекта %s в границах" % object_id)
			expect(not obstacles.has(cell), "объект %s не на препятствии" % object_id)
			var touchable: bool = reachable_set.has(cell)
			if not touchable:
				for offset in Rules.NEIGHBOR_OFFSETS:
					if reachable_set.has(cell + offset):
						touchable = true
						break
			expect(touchable, "до объекта %s можно дойти и взаимодействовать" % object_id)
		var transitions: Array = map.get("transitions", [])
		expect(transitions.size() > 0, "у карты %s есть переходы" % location_id)
		var targets: Array = []
		for transition_value in transitions:
			var transition: Dictionary = transition_value
			targets.append(String(transition.get("to", "")))
			var exit_label: String = String(transition.get("label_key", ""))
			expect(ru.has(exit_label), "ключ перехода %s есть в ru.json" % exit_label)
			var to_id: String = String(transition.get("to", ""))
			expect(maps.has(to_id), "переход %s ведёт в существующую локацию" % to_id)
			if maps.has(to_id):
				var target_map: Dictionary = maps[to_id]
				var target_spawn: Vector2i = transition.get("spawn", GridCore.INVALID_CELL)
				expect(GridCore.in_bounds(target_spawn), "spawn перехода %s в границах" % to_id)
				expect(not Rules.is_blocked(target_map, target_spawn), "spawn перехода %s проходим" % to_id)
				expect(Rules.transition_at(target_map, target_spawn).is_empty(), "spawn прибытия не совпадает с переходом")
		targets.sort()
		eq(targets, EXPECTED_NEIGHBORS[location_id], "связи локации %s" % location_id)


func test_route_meridian_slag_camp_nest_and_back() -> void:
	var maps: Dictionary = WorldData.load_maps()
	var state: Dictionary = Rules.create_state(WorldData.START_LOCATION, maps[WorldData.START_LOCATION])
	var route: Array[String] = [
		"loc_meridian7",
		"loc_slag_fields",
		"loc_covenant_camp",
		"loc_scorpion_nest",
		"loc_covenant_camp",
		"loc_slag_fields",
		"loc_meridian7",
	]
	var visited: Array[String] = [String(state["location_id"])]
	for index in range(1, route.size()):
		var target_id: String = route[index]
		var map: Dictionary = maps[String(state["location_id"])]
		var transition: Dictionary = {}
		for transition_value in map["transitions"]:
			if String((transition_value as Dictionary).get("to", "")) == target_id:
				transition = transition_value
				break
		expect(not transition.is_empty(), "переход %s -> %s существует" % [state["location_id"], target_id])
		if transition.is_empty():
			return
		var path: Array[Vector2i] = Rules.find_path(
			map, state["player_cell"], transition["cell"]
		)
		expect(not path.is_empty(), "путь к переходу %s -> %s достижим" % [state["location_id"], target_id])
		for cell in path:
			var delta: Vector2i = cell - (state["player_cell"] as Vector2i)
			var direction: String = _direction_for_offset(delta)
			expect(not direction.is_empty(), "шаг пути — соседняя клетка")
			state = Rules.step(state, map, direction)
			eq(state["player_cell"], cell, "шаг по пути в %s" % str(cell))
		var found: Dictionary = Rules.transition_at(map, state["player_cell"])
		eq(found.get("id", ""), transition.get("id", ""), "игрок дошёл до перехода")
		state = Rules.change_location(
			state, target_id, maps[target_id], transition["spawn"]
		)
		eq(state["location_id"], target_id, "переход в локацию %s" % target_id)
		eq(state["player_cell"], transition["spawn"], "spawn прибытия в %s" % target_id)
		expect(
			Rules.transition_at(maps[target_id], state["player_cell"]).is_empty(),
			"прибытие не вызывает немедленный обратный переход"
		)
		visited.append(target_id)
	eq(visited, route, "маршрут пройден туда и обратно")
	eq(state["location_id"], "loc_meridian7", "возврат в Меридиан-7")
