extends Camera2D
## 主菜单背景摄像机：在地图范围内沿对角线缓慢漂流，碰到地图边缘反弹。

@export var map_layer: TileMapLayer
## 固定缩放，菜单背景不做缩放操作
@export var view_zoom := 0.55
## 世界像素/秒
@export var drift_speed := 150.0

var _map_rect := Rect2()
var _dir := Vector2(1, 1).normalized()
var _rng := RandomNumberGenerator.new()
var _moving := false


func _ready() -> void:
	position_smoothing_enabled = false
	anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
	ignore_rotation = true
	zoom = Vector2(view_zoom, view_zoom)
	make_current()
	_rng.randomize()

	if map_layer == null:
		map_layer = _find_tilemap(get_tree().current_scene)

	# 等 MapGenerator 把地面瓦片写完再取地图范围
	await get_tree().process_frame
	await get_tree().process_frame
	_update_map_rect()
	_pick_start()
	_moving = _map_rect.size != Vector2.ZERO


func _process(delta: float) -> void:
	if not _moving:
		return
	global_position += _dir * drift_speed * delta
	_bounce()


func _pick_start() -> void:
	if _map_rect.size == Vector2.ZERO:
		return
	var bounds := _travel_bounds()
	var min_pos: Vector2 = bounds[0]
	var max_pos: Vector2 = bounds[1]
	var center := _map_rect.get_center()
	global_position = Vector2(
		_rng.randf_range(min_pos.x, max_pos.x) if min_pos.x <= max_pos.x else center.x,
		_rng.randf_range(min_pos.y, max_pos.y) if min_pos.y <= max_pos.y else center.y)
	var dirs := [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]
	_dir = dirs[_rng.randi_range(0, dirs.size() - 1)].normalized()
	_dir = _dir.rotated(_rng.randf_range(-0.2, 0.2))


## 视野中心允许停留的范围；视野比地图大的轴会退化成地图中心
func _travel_bounds() -> Array:
	var half := get_viewport_rect().size * 0.5 / zoom.x
	return [_map_rect.position + half, _map_rect.end - half]


func _bounce() -> void:
	var bounds := _travel_bounds()
	var min_pos: Vector2 = bounds[0]
	var max_pos: Vector2 = bounds[1]
	var center := _map_rect.get_center()

	if min_pos.x > max_pos.x:
		global_position.x = center.x
	elif global_position.x < min_pos.x:
		global_position.x = min_pos.x
		_dir.x = absf(_dir.x)
	elif global_position.x > max_pos.x:
		global_position.x = max_pos.x
		_dir.x = -absf(_dir.x)

	if min_pos.y > max_pos.y:
		global_position.y = center.y
	elif global_position.y < min_pos.y:
		global_position.y = min_pos.y
		_dir.y = absf(_dir.y)
	elif global_position.y > max_pos.y:
		global_position.y = max_pos.y
		_dir.y = -absf(_dir.y)


func _update_map_rect() -> void:
	if map_layer == null or map_layer.tile_set == null:
		return
	var used := map_layer.get_used_rect()
	if used.size == Vector2i.ZERO:
		return
	var tile: Vector2i = map_layer.tile_set.tile_size
	_map_rect = Rect2(
		map_layer.global_position + Vector2(used.position) * Vector2(tile),
		Vector2(used.size) * Vector2(tile))


func _find_tilemap(n: Node) -> TileMapLayer:
	if n == null:
		return null
	if n is TileMapLayer:
		return n
	for c in n.get_children():
		var found := _find_tilemap(c)
		if found != null:
			return found
	return null
