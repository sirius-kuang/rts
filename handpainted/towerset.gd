extends TileMapLayer
## 蓝图层：在这一层上刷瓦片 = 在地图对应位置生成一栋建筑。
##
## 每种建筑对应瓦片集里的一个"图集源"(TileSetAtlasSource)：
##   图集源 0 → building_scenes[0]
##   图集源 1 → building_scenes[1]
##   ...
## 所以只要把建筑场景按图集源的顺序填进 building_scenes 就行。
##
## 本层只当蓝图用，运行时自动隐藏，避免和真正的建筑重叠显示。

## 按图集源顺序排列的建筑场景。留空的位置表示该图集源不生成东西。
@export var building_scenes: Array[PackedScene] = []

## 留空 building_scenes 时用的默认表，按图集源顺序对应：
##   0 = Tower.png      1 = EnemyTower.png
const DEFAULT_SCENES := [
	preload("res://handpainted/tower.tscn"),
	preload("res://handpainted/enemy_castle.tscn"),
]

## 大型建筑专用表（格子更大，单独一个蓝图层）
const BIG_SCENES := [
	preload("res://handpainted/castle_big.tscn"),
]

## 装饰专用表（金矿 / 灌木 / 石头），对应 decor_tileset 的图集源 0 / 1 / 2
const DECOR_SCENES := [
	preload("res://handpainted/gold_mine.tscn"),
	preload("res://handpainted/bush.tscn"),
	preload("res://handpainted/stone.tscn"),
]

## 生成的建筑挂到哪个节点下；留空就挂到 map 自己
@export var buildings_root: Node2D

## 格子中心 -> 建筑锚点的额外偏移（瓦片尺寸和建筑贴图尺寸不一致时才需要）
@export var align_offset := Vector2.ZERO

## 运行时把蓝图层藏起来
@export var hide_marker := true

## 用哪张默认表：small = 塔/小城堡，big = 大城堡，decor = 金矿/灌木/石头
@export_enum("small", "big", "decor") var default_set := "small"


func _ready() -> void:
	var root: Node = buildings_root if buildings_root != null else get_parent()
	var scenes: Array = building_scenes
	if scenes.is_empty():
		if default_set == "big":
			scenes = BIG_SCENES
		elif default_set == "decor":
			scenes = DECOR_SCENES
		else:
			scenes = DEFAULT_SCENES

	for cell in get_used_cells():
		var source_id := get_cell_source_id(cell)
		if source_id < 0 or source_id >= scenes.size():
			continue

		var scene: PackedScene = scenes[source_id]
		if scene == null:
			continue

		var building: Node2D = scene.instantiate()
		# unique name from grid coords, otherwise siblings get renamed to @StaticBody2D@N
		building.name = "%s_%d_%d" % [building.name, cell.x, cell.y]
		root.add_child(building)
		building.global_position = global_transform * (map_to_local(cell) + align_offset)

		# 把瓦片在图集里的坐标告诉场景，用来挑变体（第几种金矿 / 第几帧灌木…）
		var atlas := get_cell_atlas_coords(cell)
		if building.has_method("apply_variant"):
			building.call("apply_variant", atlas.x, atlas.y)

	if hide_marker:
		visible = false
