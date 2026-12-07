extends Node2D
## 挂在 map 根节点上：左键点选 / 框选士兵，点塔打开面板，右键移动/进塔/攻击。

## 框选框和移动标记画在 UI CanvasLayer 里，避免被高台草地前景挡住
class SelectionOverlay extends Node2D:
	var active := false
	var drag_start := Vector2.ZERO
	var drag_current := Vector2.ZERO
	var marker_world := Vector2.ZERO
	var marker_alpha := 0.0

	func _draw() -> void:
		if active:
			var rect := Rect2(drag_start, Vector2.ZERO).expand(drag_current)
			draw_rect(rect, Color(0.35, 1.0, 0.45, 0.12), true)
			draw_rect(rect, Color(0.35, 1.0, 0.45, 0.85), false, 2.0)
		if marker_alpha > 0.0:
			var p := get_viewport().get_canvas_transform() * marker_world
			var a := clampf(marker_alpha, 0.0, 1.0)
			draw_arc(p, 16.0, 0.0, TAU, 28, Color(0.4, 1.0, 0.5, a), 2.0)
			draw_circle(p, 2.5, Color(0.4, 1.0, 0.5, a))

@export var tower_mask: int = 1
## 点击单位/敌人的世界像素容差
@export var click_radius := 56.0
@export var player_team := 0
@export var marker_life := 0.35
## 屏幕像素：按下后移动超过这个距离才算框选
@export var drag_threshold := 8.0
## 多单位移动时，编队格子的间距（世界像素）
@export var formation_spacing := 80.0

## 多单位攻城时的扇形包围：相邻两人的角度间隔与扇面最大张角（弧度）
const SIEGE_FAN_SPACING := 0.42
const SIEGE_FAN_MAX_ARC := 2.4

var _selected: Array[Node2D] = []

enum Mode { NORMAL, DEPLOY }
var _mode: int = Mode.NORMAL
var _deploy_icon: Node2D = null
var _deploy_unit: Node2D = null
var _deploy_tower: Node2D = null
var _marker_pos := Vector2.ZERO
var _marker_left := 0.0
var _dragging := false
var _drag_start := Vector2.ZERO
var _drag_current := Vector2.ZERO
var _right_dragging := false
var _right_moved := 0.0
var _range_unit: Node2D = null
var _overlay: SelectionOverlay = null


func _ready() -> void:
	var ui := get_node_or_null("ui") as CanvasLayer
	if ui != null:
		_overlay = SelectionOverlay.new()
		_overlay.name = "SelectionOverlay"
		ui.add_child(_overlay)
		ui.move_child(_overlay, 0)
	_sync_overlay()
	var status := _status_panel()
	if status != null and status.has_signal("unit_type_clicked"):
		status.unit_type_clicked.connect(_on_status_type_clicked)


## 拖拽中的移动和松开在 _input 里处理，避免松开事件被 UI 吃掉后框选卡住
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _dragging:
			_drag_current = event.position
			_sync_overlay()
		if _right_dragging:
			_right_moved += event.relative.length()
			var cam := get_viewport().get_camera_2d()
			if cam != null and cam.has_method("pan_by_screen"):
				cam.pan_by_screen(event.relative)
		return

	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.pressed:
		return

	if mb.button_index == MOUSE_BUTTON_LEFT and _dragging:
		_dragging = false
		_finish_left_release(mb.position)
		_sync_overlay()
		get_viewport().set_input_as_handled()
	elif mb.button_index == MOUSE_BUTTON_RIGHT and _right_dragging:
		_right_dragging = false
		# 短按右键才下指令；拖过阈值视为拖动地图
		if _right_moved < drag_threshold:
			_order_right_click(_screen_to_world(mb.position))
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return

	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			_dragging = true
			_drag_start = mb.position
			_drag_current = mb.position
			_sync_overlay()
			get_viewport().set_input_as_handled()
		MOUSE_BUTTON_RIGHT:
			_right_dragging = true
			_right_moved = 0.0
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _marker_left > 0.0:
		_marker_left -= delta
		_sync_overlay()

	# 进塔/死亡后把无效单位从选中列表里剔除
	var before := _selected.size()
	_live_selected()
	if _selected.size() != before:
		_refresh_status()
		_refresh_attack_range()


func _finish_left_release(screen_pos: Vector2) -> void:
	if _drag_start.distance_to(screen_pos) < drag_threshold:
		_on_left_click(_screen_to_world(screen_pos))
		return

	var panel = get_tree().get_first_node_in_group("tower_panel")
	if panel != null:
		panel.close()

	var a := _screen_to_world(_drag_start)
	var b := _screen_to_world(screen_pos)
	var rect := Rect2(a, Vector2.ZERO).expand(b)

	var picked: Array[Node2D] = []
	for node in get_tree().get_nodes_in_group("selectable"):
		if node is Node2D:
			var unit := node as Node2D
			if rect.has_point(unit.global_position):
				picked.append(unit)
	# 框住树丛时把藏在里面的单位也选上
	for bush in get_tree().get_nodes_in_group("bush"):
		if not (bush is Node2D):
			continue
		var bush_node := bush as Node2D
		var bush_center: Vector2 = bush_node.global_position \
			+ bush_node.get_meta("bush_center_offset", Vector2.ZERO)
		if not rect.has_point(bush_center):
			continue
		var radius := float(bush_node.get_meta("hide_radius", 84.0))
		for node in get_tree().get_nodes_in_group("selectable"):
			if node is Node2D:
				var bush_unit := node as Node2D
				if bush_unit.global_position.distance_to(bush_center) <= radius + 24.0:
					if not picked.has(bush_unit):
						picked.append(bush_unit)
	_set_selected(picked)


func _on_left_click(world_pos: Vector2) -> void:
	# 0) 正在等出塔落点：点哪里就把那个单位放到哪里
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


# ---------- 右键 ----------

func _order_right_click(world_pos: Vector2) -> void:
	# 出塔选点状态：右键 = 取消，不下任何移动命令
	if _mode == Mode.DEPLOY:
		_cancel_deploy()
		return

	var live := _live_selected()

	if not live.is_empty():
		var tower := _pick_tower(world_pos)
		if tower != null:
			var can_enter := false
			if tower.has_method("can_be_entered_by"):
				can_enter = bool(tower.call("can_be_entered_by", player_team))
			else:
				var tower_team = tower.get("team")
				can_enter = tower_team != null and int(tower_team) == player_team
			if not can_enter:
				# 敌方塔楼、没拆掉的中立塔楼：右键 = 攻击
				if _order_attack(live, tower):
					_show_marker(tower.global_position)
					return
			else:
				# 己方/可进驻的废墟：右键 = 进去占领或驻防
				for u in live:
					if u.has_method("enter_tower"):
						u.enter_tower(tower)
						_mark_manual(u)
				_show_marker(world_pos)
				return

		var hostile := _pick_hostile(world_pos)
		if hostile != null and _order_attack(live, hostile):
			_show_marker(hostile.global_position)
			return

		var mine := _pick_gold_mine(world_pos)
		if mine != null:
			var ordered := false
			for u in live:
				if u.has_method("mine_at") and u.mine_at(mine, true):
					_mark_manual(u)
					ordered = true
			if ordered:
				_show_marker(world_pos)
				return

	_order_move(world_pos)


## 多个可攻击单位会分配目标周围的包围位，从不同方向压上去
func _order_attack(units: Array[Node2D], target: Node2D) -> bool:
	var attackers: Array[Node2D] = []
	for u in units:
		if u.has_method("can_attack") and u.can_attack():
			attackers.append(u)
	if attackers.is_empty():
		return false

	if attackers.size() == 1:
		if attackers[0].attack(target, true):
			_mark_manual(attackers[0])
			return true
		return false

	var target_pos := target.global_position
	# 以队伍所在的一侧为中心展开扇形，而不是围着目标绕一整圈
	var avg := Vector2.ZERO
	for a in attackers:
		avg += a.global_position - target_pos
	var base_angle := avg.angle() if avg.length() > 1.0 else 0.0
	attackers.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		return angle_difference(base_angle, (a.global_position - target_pos).angle()) \
			< angle_difference(base_angle, (b.global_position - target_pos).angle())
	)

	var count := attackers.size()
	var span := minf(SIEGE_FAN_MAX_ARC, SIEGE_FAN_SPACING * float(count - 1))
	var step := span / float(maxi(1, count - 1))
	var start_angle := base_angle - span * 0.5
	# 打建筑时把塔身半径算进去，包围位才会落在塔外
	var target_reach := 0.0
	if target.has_method("get_hit_radius"):
		target_reach = float(target.call("get_hit_radius"))
	# 塔身阻挡区比节点原点大，包围半径至少要用塔身给的通行半径
	var building_radius := 0.0
	if target.has_method("get_approach_radius"):
		building_radius = float(target.call("get_approach_radius"))
	var ordered := false
	for i in count:
		var angle := start_angle + step * float(i)
		var radius: float = maxf(
			float(attackers[i].get("attack_range")) - 10.0 + target_reach, 40.0)
		radius = maxf(radius, building_radius)
		if attackers[i].has_method("attack_surround"):
			if attackers[i].attack_surround(target, angle, radius, true):
				_mark_manual(attackers[i])
				ordered = true
		elif attackers[i].has_method("attack") and attackers[i].attack(target, true):
			_mark_manual(attackers[i])
			ordered = true
	return ordered


# ---------- 出塔：点塔顶图标 → 再点地图选落点 ----------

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
			var u = c.get("unit")
			# 只能放出自己阵营的驻军，不能操作敌方塔楼里的人
			if u is Node2D and u.get("team") != null and int(u.get("team")) != player_team:
				continue
			return c
	return null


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
		var released = tower.call("release", unit)
		if not released:
			return

	if unit.has_method("move_to"):
		unit.move_to(world_pos)
		_mark_manual(unit)
	elif unit.has_method("walk_out"):
		unit.walk_out(world_pos)
		_mark_manual(unit)

	_show_marker(world_pos)


func _cancel_deploy() -> void:
	_clear_deploy()


func _clear_deploy() -> void:
	if _deploy_icon != null and is_instance_valid(_deploy_icon):
		_deploy_icon.modulate = Color.WHITE
	_deploy_icon = null
	_deploy_unit = null
	_deploy_tower = null
	_mode = Mode.NORMAL


func _pick_tower(world_pos: Vector2) -> Node2D:
	for h in _query(world_pos, tower_mask, true):
		var c = h.collider
		if c is Node2D and c.is_in_group("garrisonable"):
			return c                                    # 命中的是塔本体 StaticBody2D
		var p = c.get_parent()
		if p is Node2D and p.is_in_group("garrisonable"):
			return p                                    # 命中的是塔下的 Area2D
	return null


func _pick_hostile(world_pos: Vector2) -> Node2D:
	var best: Node2D = null
	var best_dist := click_radius
	for node in get_tree().get_nodes_in_group("units"):
		if not (node is Node2D):
			continue
		var unit := node as Node2D
		var dist := unit.global_position.distance_to(world_pos)
		if dist >= best_dist:
			continue
		var t = unit.get("team")
		if t != null and int(t) != player_team:
			best = unit
			best_dist = dist
	return best


func _pick_gold_mine(world_pos: Vector2) -> Node2D:
	var best: Node2D = null
	var best_dist := click_radius + 16.0
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if not (node is Node2D):
			continue
		var mine := node as Node2D
		var dist := mine.global_position.distance_to(world_pos)
		if dist < best_dist:
			best = mine
			best_dist = dist
	return best


func _select_at(world_pos: Vector2) -> void:
	# 点树丛时优先选中藏在里面的单位
	var hidden: Array[Node2D] = []
	for bush in get_tree().get_nodes_in_group("bush"):
		if not (bush is Node2D):
			continue
		var b := bush as Node2D
		var bush_center: Vector2 = b.global_position \
			+ b.get_meta("bush_center_offset", Vector2.ZERO)
		var radius := float(b.get_meta("hide_radius", 84.0))
		if world_pos.distance_to(bush_center) > radius:
			continue
		for node in get_tree().get_nodes_in_group("selectable"):
			if node is Node2D:
				var bush_unit := node as Node2D
				if bush_unit.global_position.distance_to(bush_center) <= radius + 24.0 \
						and not hidden.has(bush_unit):
					hidden.append(bush_unit)
	if not hidden.is_empty():
		_set_selected(hidden)
		return

	var best: Node2D = null
	var best_dist := click_radius
	for node in get_tree().get_nodes_in_group("selectable"):
		if not (node is Node2D):
			continue
		var unit := node as Node2D
		var dist := unit.global_position.distance_to(world_pos)
		if dist < best_dist:
			best = unit
			best_dist = dist
	var picked: Array[Node2D] = []
	if best != null:
		picked.append(best)
	_set_selected(picked)


func _query(world_pos: Vector2, mask: int, with_areas := false) -> Array:
	var params := PhysicsPointQueryParameters2D.new()
	params.position = world_pos
	params.collision_mask = mask
	params.collide_with_bodies = true
	params.collide_with_areas = with_areas
	return get_world_2d().direct_space_state.intersect_point(params, 16)


# ---------- 选中 ----------

func _set_selected(units: Array[Node2D]) -> void:
	for u in _selected:
		if is_instance_valid(u):
			u.is_selected = false
	_selected.clear()
	for u in units:
		if is_instance_valid(u) and u.is_inside_tree() and u.is_in_group("selectable"):
			if not _selected.has(u):
				_selected.append(u)
				u.is_selected = true
	_refresh_status()
	_refresh_attack_range()


func _refresh_attack_range() -> void:
	if _range_unit != null and is_instance_valid(_range_unit):
		_range_unit.show_attack_range = false
	_range_unit = null
	if _selected.size() == 1:
		var unit := _selected[0]
		if unit.has_method("can_attack") and unit.can_attack():
			_range_unit = unit
			_range_unit.show_attack_range = true


func _live_selected() -> Array[Node2D]:
	var live: Array[Node2D] = []
	for u in _selected:
		if is_instance_valid(u) and u.is_inside_tree() and u.is_in_group("selectable"):
			live.append(u)
	_selected = live
	return live


func _refresh_status() -> void:
	var status := _status_panel()
	if status != null:
		status.show_selection(_live_selected())


func _status_panel() -> Node:
	return get_tree().get_first_node_in_group("unit_status_panel")


func _on_status_type_clicked(unit_type: String) -> void:
	var filtered: Array[Node2D] = []
	for u in _live_selected():
		var t = u.get("unit_type")
		if t != null and String(t) == unit_type:
			filtered.append(u)
	_set_selected(filtered)


# ---------- 移动 ----------

func _order_move(world_pos: Vector2) -> void:
	var live := _live_selected()
	if live.is_empty():
		return

	var cols := int(ceil(sqrt(float(live.size()))))
	var rows := int(ceil(float(live.size()) / float(cols)))
	var origin := world_pos - Vector2(float(cols - 1), float(rows - 1)) * formation_spacing * 0.5
	var pathfinder := get_tree().get_first_node_in_group("pathfinder")
	var slots: Array[Vector2] = []
	for i in live.size():
		var col := i % cols
		var row := floori(float(i) / float(cols))
		var target := origin + Vector2(float(col), float(row)) * formation_spacing
		if pathfinder != null and pathfinder.has_method("resolve_open_goal"):
			target = pathfinder.resolve_open_goal(target)
		slots.append(target)

	# 每个单位就近选择空位，避免整队交叉抢位
	var remaining: Array[Vector2] = slots.duplicate()
	for u in live:
		var best_index := 0
		var best_dist := INF
		for i in remaining.size():
			var slot: Vector2 = remaining[i]
			var d := u.global_position.distance_squared_to(slot)
			if d < best_dist:
				best_dist = d
				best_index = i
		var chosen: Vector2 = remaining[best_index]
		u.move_to(chosen)
		_mark_manual(u)
		# 手动放置的单位到位后保持原地，尤其是矿工不要再自动跑去挖矿
		if u.has_method("hold_position"):
			u.hold_position()
		if u.has_method("set_ai_destination"):
			u.set_ai_destination(chosen)
		remaining.remove_at(best_index)

	_show_marker(world_pos)


## 玩家手动命令优先于默认 AI（尤其是残血逃跑）
func _mark_manual(unit: Node2D) -> void:
	if unit != null and unit.has_method("set_manual_control"):
		unit.set_manual_control()


func _show_marker(world_pos: Vector2) -> void:
	_marker_pos = world_pos
	_marker_left = marker_life
	_sync_overlay()


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen_pos


func _sync_overlay() -> void:
	if _overlay == null:
		return
	_overlay.active = _dragging
	_overlay.drag_start = _drag_start
	_overlay.drag_current = _drag_current
	_overlay.marker_world = _marker_pos
	_overlay.marker_alpha = clampf(_marker_left / marker_life, 0.0, 1.0) \
		if marker_life > 0.0 else 0.0
	_overlay.queue_redraw()
