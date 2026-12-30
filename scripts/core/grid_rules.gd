class_name GridRules
extends RefCounted
## Изометрическая сетка 12×12 (тайл 32×16, 2:1, ромб): клетка ↔ локальные координаты.
## Формулы совпадают с TileMapLayer при tile_shape=ISOMETRIC и tile_layout=DIAMOND_DOWN.

const WIDTH: int = 12
const HEIGHT: int = 12
const TILE_WIDTH: int = 32
const TILE_HEIGHT: int = 16
const INVALID_CELL := Vector2i(-1, -1)


static func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < WIDTH and cell.y < HEIGHT


## Центр клетки в локальных координатах доски (TileMapLayer.map_to_local).
static func cell_to_local(cell: Vector2i) -> Vector2:
	return Vector2(
		float(TILE_WIDTH) * 0.5 + float(cell.x - cell.y) * float(TILE_WIDTH) * 0.5,
		float(TILE_HEIGHT) * 0.5 + float(cell.x + cell.y) * float(TILE_HEIGHT) * 0.5
	)


## Клетка, содержащая локальную точку (обратное преобразование к cell_to_local).
static func local_to_cell(local_pos: Vector2) -> Vector2i:
	var dx: float = local_pos.x - float(TILE_WIDTH) * 0.5
	var dy: float = local_pos.y - float(TILE_HEIGHT) * 0.5
	var u: float = dx / (float(TILE_WIDTH) * 0.5)
	var v: float = dy / (float(TILE_HEIGHT) * 0.5)
	return Vector2i(roundi((u + v) * 0.5), roundi((v - u) * 0.5))
