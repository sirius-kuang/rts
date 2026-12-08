extends StaticBody2D
## 石头装饰：挡路，同时让寻路把它所在的格子挖掉。
##
## 加入 blocking_building 组后，pathfinder._blocked_cells() 会读取
## 子节点里 RectangleShape2D 的尺寸，向外扩 UNIT_CLEARANCE 后把这些格子
## 从 A* 图里剔除，所以单位不会硬撞石头、而是提前绕开。

## rock_sheet.png 是 4 种石头横向排的图集，每格 128
const VARIANTS := [
	preload("res://graphics/decorations/rocks/Rock1.png"),
	preload("res://graphics/decorations/rocks/Rock2.png"),
	preload("res://graphics/decorations/rocks/Rock3.png"),
	preload("res://graphics/decorations/rocks/Rock4.png"),
]


func _ready() -> void:
	add_to_group("blocking_building")


## 由装饰瓦片集调用：按图集横坐标挑第几种石头
func apply_variant(variant_x: int, _variant_y: int) -> void:
	var s := get_node_or_null("Sprite2D") as Sprite2D
	if s == null:
		return
	s.texture = VARIANTS[clampi(variant_x, 0, VARIANTS.size() - 1)]
	# 原图是 64x64，放大到 128 的格子里
	s.scale = Vector2(2.0, 2.0)