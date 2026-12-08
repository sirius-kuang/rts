extends Camera2D
## 单屏固定相机：整张地图刚好装进屏幕，不平移、不缩放。
## 适合「城邦争霸」那种全图可见的 RTS。
##
## 缩放不是写死的 —— 每次启动读 ground 实际绘制出来的范围自动适配，
## 所以你画多大、什么形状，相机都会跟着适配。
## 地图不是 16:9 时按"整图可见"(contain) 取较小比例，比例差的那一边会露背景。

@export var map_layer: TileMapLayer
## 地图四周留白（屏幕像素）。想让边缘别贴死屏幕可以调大。
@export var edge_padding := 0.0


func _ready() -> void:
	# 关掉一切会让相机自己动的开关
	position_smoothing_enabled = false
	drag_horizontal_enabled = false
	drag_vertical_enabled = false
	anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
	ignore_rotation = true
	make_current()

	if map_layer == null:
		map_layer = _find_ground(get_tree().current_scene)

	get_viewport().size_changed.connect(refit)
	refit()

	# 有些情况 TileMap 数据要等一帧才完全就绪，再兜一次
	await get_tree().process_frame
	refit()


## 重新计算缩放和位置，让整张地图刚好装进屏幕。
## 运行中改了地图想重新适配，手动调这个即可。
func refit() -> void:
	if map_layer == null or map_layer.tile_set == null:
		return

	var used := map_layer.get_used_rect()
	if used.size == Vector2i.ZERO:
		return                                  # 地图还是空的，保持当前缩放

	var tile := Vector2(map_layer.tile_set.tile_size)
	var map_px := Vector2(used.size) * tile
	var map_origin := map_layer.global_position + Vector2(used.position) * tile

	var view := get_viewport().get_visible_rect().size - Vector2(edge_padding, edge_padding) * 2.0
	if view.x <= 0.0 or view.y <= 0.0 or map_px.x <= 0.0 or map_px.y <= 0.0:
		return

	# contain：取较小比例，保证整张图都在屏幕里
	var z: float = minf(view.x / map_px.x, view.y / map_px.y)
	zoom = Vector2(z, z)
	global_position = map_origin + map_px * 0.5


## selection.gd 右键拖动会调用这里。单屏模式下相机不动，做成空操作以免报错。
func pan_by_screen(_delta_screen: Vector2) -> void:
	pass


func _find_ground(n: Node) -> TileMapLayer:
	if n == null:
		return null
	if n is TileMapLayer and n.name == "ground":
		return n
	for c in n.get_children():
		var found := _find_ground(c)
		if found != null:
			return found
	return null
