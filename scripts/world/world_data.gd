extends RefCounted
## Загрузка карт исследования T-015 из data/maps/<id>.json.
## Правила и нормализация — в ExplorationRules; здесь только чтение файлов и id локаций.

const ExplorationCore := preload("res://scripts/core/exploration_rules.gd")
const MAPS_DIR := "res://data/maps"
const START_LOCATION := "loc_meridian7"
const LOCATION_IDS: Array[String] = [
	"loc_meridian7",
	"loc_slag_fields",
	"loc_covenant_camp",
	"loc_scorpion_nest",
]


static func map_path(location_id: String) -> String:
	if not location_id.is_valid_identifier():
		return ""
	return "%s/%s.json" % [MAPS_DIR, location_id]


## Нормализованная карта локации или {} при отсутствии/порче файла.
static func load_map(location_id: String) -> Dictionary:
	var path: String = map_path(location_id)
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("Map file not found: %s" % path)
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("Invalid map JSON: %s" % path)
		return {}
	return ExplorationCore.normalize_map(parsed as Dictionary)


## Все локации среза в фиксированном порядке; битые карты пропускаются.
static func load_maps() -> Dictionary:
	var maps: Dictionary = {}
	for location_id in LOCATION_IDS:
		var map: Dictionary = load_map(location_id)
		if not map.is_empty():
			maps[location_id] = map
	return maps
