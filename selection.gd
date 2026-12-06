extends Node2D
## 挂在 map 根节点上：
##   左键 —— 点驻军图标 → 进入出塔选点；点塔 → 开训练面板；点其他 → 选中单位
##   右键 —— 下令移动；出塔选点状态下按右键 = 取消

@export var unit_mask: int = 4
@export var tower_mask: int = 1
@export var marker_life := 0.35

enum Mode { NORMAL, DEPLOY }

var _selected: Node2D = null

var _mode: int = Mode.NORMAL
var _deploy_icon: Node2D = null
var _deploy_unit: Node2D = null
var _deploy_tower: Node2D = null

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
			if _mode == Mode.DEPLOY:
				_cancel_deploy()
			else:
				_order_move(get_global_mouse_position())
			get_viewport().set_input_as_handled()


func _on_left_click(world_pos: Vector2) -> void:
	# 0) 正在等出塔落点：点哪里就放到哪里
	if _mode == Mode.DEPLOY:
		_finish_deploy(world_pos)
		return

	# 1) 先判驻军图标 —— 图标压在塔身上，必须先于塔判定，否则永远点不到图标
	var icon := _pick_icon(world_pos)
	if icon != null:
		var u = icon.get("unit")
		if u is Node2D:
			_begin_deploy(icon, u)
			return

	# 2) 再判塔 → 打开 / 收起训练面板
	var panel = get_tree().get_first_node_in_group("tower_panel")
	var tower := _pick_tower(world_pos)

	if tower != null and panel != null:
		if panel.is_open_for(tower):
			panel.close()
		else:
			panel.open(tower)
		return

	if panel != null:
		panel.close()

	# 3) 最后才是选中场上单位
	_select_at(world_pos)


# ---------- 出塔流程 ----------

func _begin_deploy(icon: Node2D, unit: Node2D) -> void:
	_mode = Mode.DEPLOY
	_deploy_icon = icon
	_deploy_unit = unit
	_deploy_tower = _find_tower(icon)

	# 收起训练面板，免得挡住要点的地图
	var panel = get_tree().get_first_node_in_group("tower_panel")
	if panel != null:
		panel.close()

	icon.modulate = Color(0.4, 1.0, 0.4)      # 提示：正在等这个单位选落点


func _finish_deploy(world_pos: Vector2) -> void:
	var unit := _deploy_unit
	var tower := _deploy_tower
	_clear_deploy()

	if unit == null or not is_instance_valid(unit):
		return

	# 先把单位从塔里放出来（恢复可见、物理、可选），再让它走过去
	if tower != null and is_instance_valid(tower) and tower.has_method("release"):
		tower.call("release", unit)

	if unit.has_method("move_to"):
		unit.move_to(world_pos)

	_marker_pos = world_pos
	_marker_left = marker_life


func _cancel_deploy() -> void:
	_clear_deploy()


func _clear_deploy() -> void:
	if _deploy_icon != null and is_instance_valid(_deploy_icon):
		_deploy_icon.modulate = Color.WHITE
	_deploy_icon = null
	_deploy_unit = null
	_deploy_tower = null
	_mode = Mode.NORMAL


# ---------- 拾取 ----------

## 从图标往上找它所属的塔
func _find_tower(n: Node) -> Node2D:
	while n != null:
		if n is Node2D and n.is_in_group("garrisonable"):
			return n
		n = n.get_parent()
	return null


func _pick_icon(world_pos: Vector2) -> Node2D:
	for h in _query(world_pos, tower_mask, true):
		var c = h.collider
		if c is Node2D and c.is_in_group("garrison_icon"):
			return c
	return null


## 塔本体的碰撞盒，或塔身上覆盖全塔的 Area2D 都算命中
func _pick_tower(world_pos: Vector2) -> Node2D:
	for h in _query(world_pos, tower_mask, true):
		var c = h.collider
		if c is Node2D and c.is_in_group("garrisonable"):
			return c
		var p = c.get_parent()
		if p is Node2D and p.is_in_group("garrisonable"):
			return p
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


# ---------- 选中 / 移动 ----------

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


# ---------- 落点提示 ----------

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
