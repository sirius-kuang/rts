extends Node2D
## 草丛：单位藏在里面时，点草丛或框住草丛能把里面的单位选出来。
##
## selection.gd 靠 "bush" 组 + 两个 meta 判定：
##   hide_radius        半径内的可选中单位被视为"藏在草丛里"
##   bush_center_offset 草丛视觉中心相对节点原点的偏移

@export var hide_radius := 84.0
@export var bush_center_offset := Vector2.ZERO


func _ready() -> void:
	add_to_group("bush")
	set_meta("hide_radius", hide_radius)
	set_meta("bush_center_offset", bush_center_offset)


## 由装饰瓦片集调用：Bushe1.png 是 8 帧横条，按图集横坐标换帧
func apply_variant(variant_x: int, variant_y: int) -> void:
	var s := get_node_or_null("Sprite2D") as Sprite2D
	if s == null:
		return
	var atlas := s.texture as AtlasTexture
	if atlas == null:
		return
	atlas.region = Rect2(variant_x * 128, variant_y * 128, 128, 128)