extends TileMapLayer
## marker 层：刷在哪个格子，就在那里生成对应建筑。
## 本层只当"蓝图"，运行时会自动隐藏，避免和真正的塔重叠显示。

const BUILDINGS := {
	Vector2i(0, 0): preload("res://tower.tscn"),
}

## 格子中心 -> 建筑锚点（tile_size 128x256 和塔图同尺寸，填零才严丝合缝）
@export var align_offset := Vector2.ZERO

## 生成的塔挂到哪个节点下；留空就挂到 map 自己
@export var buildings_root: Node2D

## 运行时把蓝图层藏起来
@export var hide_marker := true


func _ready() -> void:
	var root: Node = buildings_root if buildings_root != null else get_parent()

	for cell in get_used_cells():
		var scene: PackedScene = BUILDINGS.get(get_cell_atlas_coords(cell), null)
		var b: Node2D = scene.instantiate()
		root.add_child(b)                                 # ★ 之前缺的就是这一句
		b.global_position = global_transform * (map_to_local(cell) + align_offset)

	if hide_marker:
		visible = false
