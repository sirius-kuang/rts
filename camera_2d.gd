extends Camera2D
## 大地图摄像机：固定缩放只显示局部，WASD 平移；
## 右键拖动平移由 selection.gd 调用 pan_by_screen。

@export var map_layer: TileMapLayer
## 屏幕像素/秒
@export var pan_speed_px := 700.0
## 初始缩放，保持原地图的显示比例
@export var view_zoom := 0.389423
## 滚轮缩放上下限（越大越近）
@export var min_view_zoom := 0.25
@export var max_view_zoom := 1.5
## 每格滚轮的缩放倍率
@export var zoom_step := 1.15
## 平滑缩放时长（秒）
@export var zoom_duration := 0.18

var _map_rect := Rect2()
var _target_zoom := 0.0
var _zoom_tween: Tween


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

	_target_zoom = clampf(view_zoom, min_view_zoom, max_view_zoom)
	zoom = Vector2(_target_zoom, _target_zoom)
	_update_map_rect()
	if _map_rect.size != Vector2.ZERO:
		global_position = _map_rect.get_center()
	_clamp_position()

	# 玩家塔是延迟加入的，等一帧再对准基地
	await get_tree().process_frame
	_update_map_rect()
	_center_on_player()
	_clamp_position()


func _process(delta: float) -> void:
	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir == Vector2.ZERO:
		return
	global_position += dir.normalized() * (pan_speed_px / zoom.x) * delta
	_clamp_position()


## 鼠标拖动：delta_screen 为屏幕像素位移
func pan_by_screen(delta_screen: Vector2) -> void:
	global_position -= delta_screen / zoom.x
	_clamp_position()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom_by(zoom_step)
	elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom_by(1.0 / zoom_step)


func _zoom_by(factor: float) -> void:
	_target_zoom = clampf(_target_zoom * factor, min_view_zoom, max_view_zoom)
	if _zoom_tween != null and _zoom_tween.is_valid():
		_zoom_tween.kill()
	_zoom_tween = create_tween()
	_zoom_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_zoom_tween.tween_method(_apply_zoom, zoom.x, _target_zoom, zoom_duration)


func _apply_zoom(z: float) -> void:
	zoom = Vector2(z, z)
	_clamp_position()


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


func _update_map_rect() -> void:
	if map_layer == null or map_layer.tile_set == null:
		return
	var used: Rect2i = map_layer.get_used_rect()
	var tile: Vector2i = map_layer.tile_set.tile_size
	_map_rect = Rect2(
		map_layer.global_position + Vector2(used.position) * Vector2(tile),
		Vector2(used.size) * Vector2(tile))


func _center_on_player() -> void:
	var tower_root := get_parent().get_node_or_null("tower_in")
	if tower_root != null and tower_root.get_child_count() > 0:
		var tower := tower_root.get_child(0) as Node2D
		if tower != null:
			global_position = tower.global_position
			return
	if _map_rect.size != Vector2.ZERO:
		global_position = _map_rect.get_center()


## 视野不能越出地图
func _clamp_position() -> void:
	if _map_rect.size == Vector2.ZERO:
		return
	var half := get_viewport_rect().size * 0.5 / zoom.x
	var center := _map_rect.get_center()
	var min_pos := _map_rect.position + half
	var max_pos := _map_rect.end - half
	global_position.x = center.x if min_pos.x > max_pos.x \
		else clampf(global_position.x, min_pos.x, max_pos.x)
	global_position.y = center.y if min_pos.y > max_pos.y \
		else clampf(global_position.y, min_pos.y, max_pos.y)
