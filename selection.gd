extends Node2D
## 挂在 map 根节点上：左键选中单位 / 打开塔面板，右键下令移动。

@export var unit_mask: int = 4
@export var tower_mask: int = 1
@export var marker_life := 0.35

var _selected: Node2D = null
var _marker_pos := Vector2.ZERO
var _marker_left := 0.0


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return

	match event.button_index:
		MOUSE_BUTTON_LEFT:
			_on_left_click(get_global_mouse_position())
			get_viewport().set_input_as_handled()
		MOUSE_BUTTON_RIGHT:
			_order_move(get_global_mouse_position())
			get_viewport().set_input_as_handled()


func _on_left_click(world_pos: Vector2) -> void:
	var panel = get_tree().get_first_node_in_group("tower_panel")
	var tower := _pick_tower(world_pos)

	if tower != null and panel != null:
		if panel.is_open_for(tower):
			panel.close()          # 再点一次同一座塔 = 收起
		else:
			panel.open(tower)
		return

	if panel != null:
		panel.close()              # 点空地/单位 = 收起面板

	_select_at(world_pos)


## 点选判定：塔本体的碰撞盒，或塔身上覆盖全塔的 Area2D 都算命中
func _pick_tower(world_pos: Vector2) -> Node2D:
	for h in _query(world_pos, tower_mask, true):
		var c = h.collider
		if c is Node2D and c.is_in_group("garrisonable"):
			return c                                    # 命中的是塔本体 StaticBody2D
		var p = c.get_parent()
		if p is Node2D and p.is_in_group("garrisonable"):
			return p                                    # 命中的是塔下的 Area2D
	return null


func _select_at(world_pos: Vector2) -> void:
	var picked: Node2D = null
	for h in _query(world_pos, unit_mask):
		var c = h.collider
		if c is Node2D and c.is_in_group("selectable"):
			picked = c
			break
	_set_selected(picked)


func _query(world_pos: Vector2, mask: int, with_areas := false) -> Array:
	var params := PhysicsPointQueryParameters2D.new()
	params.position = world_pos
	params.collision_mask = mask
	params.collide_with_bodies = true
	params.collide_with_areas = with_areas
	return get_world_2d().direct_space_state.intersect_point(params, 16)


func _set_selected(unit: Node2D) -> void:
	if _selected != null and is_instance_valid(_selected):
		_selected.is_selected = false
	_selected = unit
	if _selected != null:
		_selected.is_selected = true


func _order_move(world_pos: Vector2) -> void:
	if _selected == null or not is_instance_valid(_selected):
		return
	if not _selected.has_method("move_to"):
		return
	_selected.move_to(world_pos)
	_marker_pos = world_pos
	_marker_left = marker_life


func _process(delta: float) -> void:
	if _marker_left > 0.0:
		_marker_left -= delta
		queue_redraw()


func _draw() -> void:
	if _marker_left <= 0.0:
		return
	var a := clampf(_marker_left / marker_life, 0.0, 1.0)
	draw_arc(_marker_pos, 16.0, 0.0, TAU, 28, Color(0.4, 1.0, 0.5, a), 2.0)
	draw_circle(_marker_pos, 2.5, Color(0.4, 1.0, 0.5, a))
