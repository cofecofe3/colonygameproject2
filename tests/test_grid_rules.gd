extends "res://tests/test_case.gd"

const GridCore := preload("res://scripts/core/grid_rules.gd")


func test_grid_constants_and_bounds() -> void:
	eq(GridCore.WIDTH, 12, "ширина 12")
	eq(GridCore.HEIGHT, 12, "высота 12")
	eq(GridCore.TILE_WIDTH, 32, "тайл 32")
	eq(GridCore.TILE_HEIGHT, 16, "тайл 16")
	eq(GridCore.INVALID_CELL, Vector2i(-1, -1), "невалидная клетка")
	for cell in [Vector2i(0, 0), Vector2i(11, 0), Vector2i(0, 11), Vector2i(11, 11), Vector2i(5, 6)]:
		eq(GridCore.in_bounds(cell), true, "в границах: %s" % str(cell))
	for cell in [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(12, 0), Vector2i(0, 12), Vector2i(12, 12)]:
		eq(GridCore.in_bounds(cell), false, "вне границ: %s" % str(cell))


func test_cell_to_local_matches_isometric_diamond() -> void:
	eq(GridCore.cell_to_local(Vector2i(0, 0)), Vector2(16, 8), "(0,0) — центр верхнего ромба")
	eq(GridCore.cell_to_local(Vector2i(1, 0)), Vector2(32, 16), "+x вниз-вправо")
	eq(GridCore.cell_to_local(Vector2i(0, 1)), Vector2(0, 16), "+y вниз-влево")
	eq(GridCore.cell_to_local(Vector2i(1, 1)), Vector2(16, 24), "диагональ вниз")
	eq(GridCore.cell_to_local(Vector2i(11, 0)), Vector2(192, 96), "правый угол")
	eq(GridCore.cell_to_local(Vector2i(0, 11)), Vector2(-160, 96), "левый угол")
	eq(GridCore.cell_to_local(Vector2i(11, 11)), Vector2(16, 184), "нижний угол")


func test_local_to_cell_roundtrip_for_all_cells() -> void:
	for x in range(GridCore.WIDTH):
		for y in range(GridCore.HEIGHT):
			var cell := Vector2i(x, y)
			var center: Vector2 = GridCore.cell_to_local(cell)
			eq(GridCore.local_to_cell(center), cell, "центр клетки %s" % str(cell))
	for cell in [Vector2i(0, 0), Vector2i(3, 7), Vector2i(11, 11)]:
		var center: Vector2 = GridCore.cell_to_local(cell)
		for offset in [Vector2(6, 3), Vector2(-6, -3), Vector2(0, 6), Vector2(10, 0), Vector2(0, -6)]:
			eq(GridCore.local_to_cell(center + offset), cell, "точка внутри клетки %s + %s" % [str(cell), str(offset)])
