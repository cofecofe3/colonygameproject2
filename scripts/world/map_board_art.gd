extends RefCounted
## Плейсхолдер-графика карты исследования T-015: тайлсет, пропсы, выходы, игрок.
## Только визуал; геометрия клеток — в GridRules, логика — в MapBoard/ExplorationRules.

const GridCore := preload("res://scripts/core/grid_rules.gd")

const SOURCE_ID: int = 0
const GROUND_TILES: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0)]
const OBSTACLE_TILE := Vector2i(2, 0)
const PROP_COLORS: Dictionary = {
	"terminal": Color(0.40, 0.62, 0.72),
	"crate": Color(0.66, 0.48, 0.28),
	"tracks": Color(0.48, 0.42, 0.36),
	"door": Color(0.55, 0.42, 0.68),
	"body": Color(0.52, 0.54, 0.50),
}
const TRANSITION_COLOR := Color(0.32, 0.78, 0.86, 0.9)
const PLAYER_COLOR := Color(0.31, 0.70, 0.65)


static func build_placeholder_tileset() -> TileSet:
	var image := Image.create(GridCore.TILE_WIDTH * 3, GridCore.TILE_HEIGHT, false, Image.FORMAT_RGBA8)
	_draw_placeholder_tile(image, 0, Color(0.13, 0.19, 0.22), Color(0.20, 0.27, 0.31))
	_draw_placeholder_tile(image, GridCore.TILE_WIDTH, Color(0.16, 0.22, 0.25), Color(0.24, 0.32, 0.36))
	_draw_placeholder_tile(
		image,
		GridCore.TILE_WIDTH * 2,
		Color(0.42, 0.31, 0.20),
		Color(0.62, 0.45, 0.27),
		Color(0.56, 0.40, 0.24)
	)
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	var tile_set := TileSet.new()
	tile_set.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	tile_set.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	tile_set.tile_size = Vector2i(GridCore.TILE_WIDTH, GridCore.TILE_HEIGHT)
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(GridCore.TILE_WIDTH, GridCore.TILE_HEIGHT)
	for tile in [GROUND_TILES[0], GROUND_TILES[1], OBSTACLE_TILE]:
		source.create_tile(tile)
	tile_set.add_source(source, SOURCE_ID)
	return tile_set


static func _draw_placeholder_tile(
	image: Image,
	origin_x: int,
	fill: Color,
	border: Color,
	inner: Color = Color(0, 0, 0, 0)
) -> void:
	for y in range(GridCore.TILE_HEIGHT):
		for x in range(GridCore.TILE_WIDTH):
			var distance: float = (
				absf(float(x) - 15.5) / 16.0 + absf(float(y) - 7.5) / 8.0
			)
			if distance > 1.0:
				continue
			var color: Color = fill
			if distance > 0.84:
				color = border
			elif inner.a > 0.0 and distance < 0.42:
				color = inner
			image.set_pixel(origin_x + x, y, color)


static func create_prop(item: Dictionary) -> Node2D:
	var cell: Vector2i = item.get("cell", GridCore.INVALID_CELL)
	var kind: String = String(item.get("kind", ""))
	var object_id: String = String(item.get("id", ""))
	var node := Node2D.new()
	node.name = "Object_%s" % object_id
	node.position = GridCore.cell_to_local(cell)
	node.set_meta("id", object_id)
	node.set_meta("kind", kind)
	node.set_meta("cell", cell)
	node.set_meta("blocking", bool(item.get("blocking", true)))
	var shadow := Polygon2D.new()
	shadow.polygon = PackedVector2Array([
		Vector2(-8, 0), Vector2(0, -4), Vector2(8, 0), Vector2(0, 4),
	])
	shadow.color = Color(0, 0, 0, 0.3)
	node.add_child(shadow)
	var body := Polygon2D.new()
	body.name = "Body"
	body.polygon = _prop_polygon(kind)
	body.color = PROP_COLORS.get(kind, Color(0.7, 0.7, 0.7))
	body.set_meta("kind", kind)
	node.add_child(body)
	return node


static func _prop_polygon(kind: String) -> PackedVector2Array:
	match kind:
		"terminal":
			return PackedVector2Array([
				Vector2(-7, 0), Vector2(-7, -16), Vector2(7, -16), Vector2(7, 0), Vector2(0, 3),
			])
		"crate":
			return PackedVector2Array([
				Vector2(-6, 1), Vector2(-6, -9), Vector2(6, -9), Vector2(6, 1), Vector2(0, 4),
			])
		"tracks":
			return PackedVector2Array([
				Vector2(-9, 0), Vector2(0, -4), Vector2(9, 0), Vector2(0, 4),
			])
		"door":
			return PackedVector2Array([
				Vector2(-7, 2), Vector2(-7, -18), Vector2(7, -18), Vector2(7, 2), Vector2(0, 5),
			])
		"body":
			return PackedVector2Array([
				Vector2(-9, 0), Vector2(-6, -5), Vector2(6, -5), Vector2(9, 0),
				Vector2(6, 4), Vector2(-6, 4),
			])
	return PackedVector2Array([
		Vector2(-6, 1), Vector2(-6, -9), Vector2(6, -9), Vector2(6, 1),
	])


static func create_exit_marker(item: Dictionary) -> Node2D:
	var cell: Vector2i = item.get("cell", GridCore.INVALID_CELL)
	var transition_id: String = String(item.get("id", ""))
	var node := Node2D.new()
	node.name = "Exit_%s" % transition_id
	node.position = GridCore.cell_to_local(cell)
	node.set_meta("id", transition_id)
	node.set_meta("cell", cell)
	node.set_meta("to", String(item.get("to", "")))
	var arrow := Polygon2D.new()
	arrow.name = "Arrow"
	arrow.polygon = PackedVector2Array([
		Vector2(-9, 0), Vector2(0, -5), Vector2(9, 0), Vector2(0, 5),
	])
	arrow.color = TRANSITION_COLOR
	node.add_child(arrow)
	return node


static func create_player_marker() -> Node2D:
	var marker := Node2D.new()
	marker.name = "Player"
	marker.set_meta("cell", GridCore.INVALID_CELL)
	var shadow := Polygon2D.new()
	shadow.name = "Shadow"
	shadow.polygon = PackedVector2Array([
		Vector2(-10, 0), Vector2(0, -5), Vector2(10, 0), Vector2(0, 5),
	])
	shadow.color = Color(0, 0, 0, 0.35)
	marker.add_child(shadow)
	var body := Polygon2D.new()
	body.name = "Body"
	body.polygon = PackedVector2Array([
		Vector2(-7, 0), Vector2(-6, -11), Vector2(-3, -19),
		Vector2(3, -19), Vector2(6, -11), Vector2(7, 0), Vector2(0, 4),
	])
	body.color = PLAYER_COLOR
	marker.add_child(body)
	return marker
