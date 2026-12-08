extends Node
## 从手绘的 TileMapLayer 里读出寻路需要的语义数据。
##
## 输出的字典结构和 map_generator.gd 的 get_nav_data() 完全一致，
## 所以 pathfinder.gd 不用改逻辑，只换数据来源。
##
## 语义来源：
##   ground 层瓦片的 Custom Data Layer（在 TileSet 编辑器里给每种瓦片勾选）
##     nav_solid  不可走（墙、深水边缘、建筑地基）
##     nav_high   二层/高台
##     nav_stair  楼梯，唯一允许跨层的格子
##     nav_stone  石头装饰（可走，寻路会避让）
##   water 层的所有已绘制格子 = 水面
##   towerset 层里刷了金矿蓝图的格子 = 金矿

@export var ground: TileMapLayer
@export var water: TileMapLayer
@export var towerset: TileMapLayer
## 二层顶面。这一层上画出来的格子整体视为高台（比逐个瓦片勾 nav_high 省事）
@export var upper: TileMapLayer


func _ready() -> void:
	add_to_group("map_nav")


func get_nav_data() -> Dictionary:
	var walls := {}
	var plateau := {}
	var stairs := {}
	var stones := {}
	var water_cells := {}

	if water != null:
		for cell in water.get_used_cells():
			water_cells[cell] = true

	if upper != null:
		for cell in upper.get_used_cells():
			plateau[cell] = true

	if ground != null and ground.tile_set != null:
		for cell in ground.get_used_cells():
			# 瓦片自带物理碰撞的格子也当墙：让寻路和物理完全一致，
			# 不用再靠逐个瓦片勾 nav_solid（那样会误伤内陆的装饰瓦片）
			if _has_flag(ground, cell, "nav_solid") or _tile_has_collision(ground, cell):
				walls[cell] = true
			if _has_flag(ground, cell, "nav_high"):
				plateau[cell] = true
			if _has_flag(ground, cell, "nav_stair"):
				stairs[cell] = true
			if _has_flag(ground, cell, "nav_stone"):
				stones[cell] = true

	return {
		"plateau": plateau,
		"stairs": stairs,
		"stones": stones,
		"mines": {},
		"water": water_cells,
		"stair_diagonals": _derive_stair_diagonals(stairs, plateau),
		"walls": walls,
	}


## 这格的瓦片是否带物理碰撞多边形（任一物理层）
func _tile_has_collision(layer: TileMapLayer, cell: Vector2i) -> bool:
	if layer.tile_set == null:
		return false
	var data := layer.get_cell_tile_data(cell)
	if data == null:
		return false
	for i in layer.tile_set.get_physics_layers_count():
		if data.get_collision_polygons_count(i) > 0:
			return true
	return false


## 读某个格子的某个 bool 自定义数据
func _has_flag(layer: TileMapLayer, cell: Vector2i, key: String) -> bool:
	var ts := layer.tile_set
	if ts == null:
		return false

	var layer_id := ts.get_custom_data_layer_by_name(key)
	if layer_id < 0:
		return false

	var source_id := layer.get_cell_source_id(cell)
	if source_id < 0:
		return false

	var source := ts.get_source(source_id) as TileSetAtlasSource
	if source == null:
		return false

	var coords := layer.get_cell_atlas_coords(cell)
	var alt := layer.get_cell_alternative_tile(cell)
	if not source.has_tile(coords):
		return false

	var data := source.get_tile_data(coords, alt)
	if data == null:
		return false

	return bool(data.get_custom_data_by_layer_id(layer_id))


## 楼梯的跨层连线：楼梯格的斜角邻格如果是二层，就把两者连起来。
## 生成器原本是靠内部记录算的，手绘方案下从瓦片自动推导。
func _derive_stair_diagonals(stairs: Dictionary, plateau: Dictionary) -> Array:
	var out := []
	var diagonals := [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

	for cell in stairs:
		for d in diagonals:
			var neighbor: Vector2i = cell + d
			if plateau.has(neighbor):
				out.append([cell, neighbor])
	return out
