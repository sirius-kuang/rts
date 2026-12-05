extends Camera2D
## 相机固定不动，视野精确框住整张地图。

# 把 map.tscn 里的 TileMapLayer 拖进来；留空会自动在场景里找第一个
@export var map_layer: TileMapLayer

## 0 = 整张地图完整可见（比例不符时留边）
## 1 = 铺满屏幕（比例不符时裁掉地图边缘）
@export_enum("完整可见 Contain", "铺满屏幕 Cover") var fit_mode: int = 0

## 地图四周留白（设计分辨率下的像素）
@export var padding: float = 0.0


func _ready() -> void:
	# 把一切会"让相机自己动"的开关关掉
	position_smoothing_enabled = false
	drag_horizontal_enabled = false
	drag_vertical_enabled = false
	anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
	ignore_rotation = true
	make_current()

	if map_layer == null:
		map_layer = _find_tilemap(get_tree().current_scene)

	get_viewport().size_changed.connect(_fit)
	_fit()


func _find_tilemap(n: Node) -> TileMapLayer:
	for c in n.get_children():
		if c is TileMapLayer:
			return c
		var found := _find_tilemap(c)
		if found != null:
			return found
	return null


func _fit() -> void:
	if map_layer == null or map_layer.tile_set == null:
		push_warning("Camera2D: 没找到 TileMapLayer，或它没设置 TileSet")
		return

	var used: Rect2i = map_layer.get_used_rect()          # 图块坐标，不一定从 (0,0) 开始
	var tile: Vector2i = map_layer.tile_set.tile_size     # 你这边是 (64, 64)
	var map_size := Vector2(used.size) * Vector2(tile)

	if map_size.x <= 0.0 or map_size.y <= 0.0:
		push_warning("Camera2D: 地图是空的")
		return

	# 地图左上角的世界坐标 = 图层位置 + 图块偏移
	var map_origin := map_layer.global_position + Vector2(used.position) * Vector2(tile)

	# ① 位置：对准地图中心，之后永不改变
	global_position = map_origin + map_size * 0.5

	# ② 缩放：让相机视野尺寸等于地图尺寸
	var view := get_viewport().get_visible_rect().size - Vector2(padding, padding) * 2.0
	var zx := view.x / map_size.x
	var zy := view.y / map_size.y
	var z := minf(zx, zy) if fit_mode == 0 else maxf(zx, zy)
	zoom = Vector2(z, z)

	print("地图像素尺寸: ", map_size, " | 视野: ", view, " | zoom: ", z)
