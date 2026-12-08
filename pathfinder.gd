extends Node
## 基于地面 TileMap 的 A* 寻路。塔等静态建筑会作为障碍，
## 调用时也可以把附近的其它单位临时标成障碍，让士兵绕开同伴。

const UNIT_CLEARANCE := 34.0
const DYNAMIC_BLOCK_RADIUS := 52.0
## 拉直路径时给单位半径留的边距。单位碰撞圆比脚底高 12px，
## 只留半径 22 会在经过石头/墙体边缘时让碰撞圆插进障碍里
const PATH_CLEARANCE := 34.0
## 水面在寻路里的额外代价，避免单位无谓地涉水
const WATER_WEIGHT_SCALE := 2.0
## 紧贴墙/悬崖/建筑的格子加一点代价，让 A* 默认走开阔地，减少擦墙卡住
const NEAR_OBSTACLE_WEIGHT := 1.6
## 拉直路径时单段最长距离。超长线段要做大量采样，多单位同时下令时很卡；
## 留几个直线路点对行走没有明显影响
const MAX_PULL_DIST := 500.0

var _astar := AStar2D.new()
var _ground: TileMapLayer
var _id_by_cell := {}
var _blocked_rects: Array[Rect2] = []
var _high_cells := {}
var _stair_cells := {}
var _wall_cells := {}
var _stone_cells := {}
var _mine_cells := {}
var _water_cells := {}
var _stair_diagonals: Array = []
var _stair_diagonal_lookup := {}
## 本次寻路临时禁用的格子（单位阻挡），用字典代替频繁的 AStar 引擎查询
var _disabled_now := {}
var _built := false


func _ready() -> void:
	add_to_group("pathfinder")
	await get_tree().process_frame
	await _wait_for_generator()
	_build()


## 地图可能还在重新生成（编辑器烘焙流程），等生成器就绪再建 A*
func _wait_for_generator() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var generator := scene.get_node_or_null("MapGenerator")
	if generator == null or not generator.has_method("is_ready_for_nav"):
		return
	while not generator.is_ready_for_nav():
		await get_tree().process_frame


## blockers: 世界坐标列表，附近格子会临时禁用
func find_path(from: Vector2, to: Vector2, blockers: Array = []) -> PackedVector2Array:
	if not _built or _id_by_cell.is_empty():
		return PackedVector2Array([to])

	var disabled: Array[int] = []
	_disabled_now.clear()
	for pos in blockers:
		var cell := _world_cell(pos)
		var id = _id_by_cell.get(cell)
		if id != null and not _astar.is_point_disabled(id):
			_astar.set_point_disabled(id, true)
			disabled.append(id)
			_disabled_now[id] = true

	var result := _path_points(from, to, true)

	for id in disabled:
		_astar.set_point_disabled(id, false)
	_disabled_now.clear()

	# 友军临时占的格子可能恰好堵死唯一通道。忽略它们再找一次，
	# 总比让单位拿直线当路径撞进石头里强。
	if result.is_empty() and not disabled.is_empty():
		result = _path_points(from, to)
	return result


## exact_only 为 true 时只接受真正通向目标的路；目标被临时障碍挡住则返回空，
## 让调用方决定是否去掉障碍重试
func _path_points(from: Vector2, to: Vector2, exact_only := false) -> PackedVector2Array:
	var from_id := _astar.get_closest_point(from)
	if from_id < 0:
		return PackedVector2Array()
	var to_id := _astar.get_closest_point(to)
	if to_id < 0:
		return PackedVector2Array()

	var exact_goal := true
	var ids: PackedInt64Array
	if from_id == to_id:
		ids = PackedInt64Array([from_id])
	else:
		ids = _astar.get_id_path(from_id, to_id)
	if ids.is_empty():
		if exact_only:
			return PackedVector2Array()
		# 目标不可达（被石头围出的死区、对岸等）：改成去离目标最近的可达格，
		# 不要退化成直线往障碍里冲
		to_id = _nearest_reachable_id(from_id, to)
		if to_id < 0:
			return PackedVector2Array()
		exact_goal = false
		ids = PackedInt64Array([from_id]) if to_id == from_id \
			else _astar.get_id_path(from_id, to_id)
		if ids.is_empty():
			return PackedVector2Array()

	var points := PackedVector2Array()
	for id in ids:
		points.append(_astar.get_point_position(id))

	# 去掉起点所在格的格心，避免单位先往回走
	if points.size() > 1 and _world_cell(from) == _world_cell(points[0]):
		points.remove_at(0)

	# 目标点所在格可走、且目标点本身不贴建筑时，用精确坐标替换最后一个路点
	var goal_cell := _world_cell(to)
	var goal_id = _id_by_cell.get(goal_cell)
	if exact_goal and goal_id != null and not _astar.is_point_disabled(goal_id) \
			and not _in_blocked_rect(to):
		if points.is_empty():
			points.append(to)
		else:
			points[points.size() - 1] = to

	# 用实际位置做起点拉直路径，得到任意角度的线段
	var raw := PackedVector2Array([from])
	raw.append_array(points)
	var pulled := _string_pull(raw)
	if pulled.size() > 0 and pulled[0].distance_to(from) < 0.5:
		pulled.remove_at(0)
	return pulled


## 从起点所在的连通分量里找离 target 最近的点，目标不可达时兜底
func _nearest_reachable_id(from_id: int, target: Vector2) -> int:
	var best_id := -1
	var best_dist := INF
	var seen := {from_id: true}
	var queue: Array[int] = [from_id]
	while not queue.is_empty():
		var id: int = queue.pop_back()
		if _disabled_now.has(id) or _astar.is_point_disabled(id):
			continue
		var dist := _astar.get_point_position(id).distance_squared_to(target)
		if dist < best_dist:
			best_dist = dist
			best_id = id
		for neighbor in _astar.get_point_connections(id):
			if _astar.is_point_disabled(neighbor) or seen.has(neighbor):
				continue
			seen[neighbor] = true
			queue.append(neighbor)
	return best_id


func _in_blocked_rect(pos: Vector2) -> bool:
	for rect in _blocked_rects:
		if rect.has_point(pos):
			return true
	return false


func _build() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	_ground = _find_ground(scene)
	if _ground == null or _ground.tile_set == null:
		return

	var nav := {}
	var generator := scene.get_node_or_null("MapGenerator")
	if generator != null and generator.has_method("get_nav_data"):
		nav = generator.get_nav_data()
	_high_cells = nav.get("plateau", {})
	_stair_cells = nav.get("stairs", {})
	_stone_cells = nav.get("stones", {})
	_mine_cells = nav.get("mines", {})
	_water_cells = nav.get("water", {})
	_stair_diagonals = nav.get("stair_diagonals", [])
	var walls: Dictionary = nav.get("walls", {})
	_wall_cells = walls

	var cells := {}
	for cell in _ground.get_used_cells():
		if walls.has(cell):
			continue
		cells[cell] = true
	for cell in _high_cells:
		if walls.has(cell):
			continue
		cells[cell] = true
	for cell in nav.get("stairs", {}):
		cells[cell] = true
	for cell in _water_cells:
		if walls.has(cell):
			continue
		cells[cell] = true
	if cells.is_empty():
		return

	var blocked := _blocked_cells(cells.keys())
	for cell in cells:
		if blocked.has(cell):
			continue
		var id := _astar.get_available_point_id()
		_astar.add_point(id, _cell_world(cell))
		_id_by_cell[cell] = id

	_apply_clearance_weights()

	# 同层相邻才连通；高台和地面之间只走下面的楼梯斜线
	var offsets := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]
	for cell in _id_by_cell:
		for d in offsets:
			var neighbor: Vector2i = cell + d
			if not _id_by_cell.has(neighbor):
				continue
			if d.x != 0 and d.y != 0:
				var side_a: Vector2i = cell + Vector2i(d.x, 0)
				var side_b: Vector2i = cell + Vector2i(0, d.y)
				if not _id_by_cell.has(side_a) or not _id_by_cell.has(side_b):
					continue
				# 对角不允许跨层，也不允许贴着边角绕
				if _is_high(cell) != _is_high(neighbor):
					continue
				if _is_high(side_a) != _is_high(cell) or _is_high(side_b) != _is_high(cell):
					continue
			elif _is_high(cell) != _is_high(neighbor):
				continue
			_astar.connect_points(_id_by_cell[cell], _id_by_cell[neighbor])

	# 楼梯斜线：外侧地面格和内侧高台格直连，单位沿对角线上下
	for pair in _stair_diagonals:
		var low: Vector2i = pair[0]
		var high: Vector2i = pair[1]
		if not _id_by_cell.has(low) or not _id_by_cell.has(high):
			continue
		_stair_diagonal_lookup[low] = high
		_stair_diagonal_lookup[high] = low
		_astar.connect_points(_id_by_cell[low], _id_by_cell[high])

	_built = true


func _find_ground(n: Node) -> TileMapLayer:
	if n is TileMapLayer and n.name == "ground":
		return n
	for c in n.get_children():
		var found := _find_ground(c)
		if found != null:
			return found
	return null


func _blocked_cells(used: Array) -> Dictionary:
	var blocked := {}
	_blocked_rects.clear()
	var tile := Vector2(_ground.tile_set.tile_size)
	var half := tile * 0.5
	for tower in get_tree().get_nodes_in_group("blocking_building"):
		if not (tower is Node2D):
			continue
		var rect := _tower_rect(tower as Node2D)
		if rect.size == Vector2.ZERO:
			continue
		rect = rect.grow(UNIT_CLEARANCE)
		_blocked_rects.append(rect)
		# 只要格子的方形与建筑膨胀区有任何重叠就封掉，
		# 避免 A* 从“格心在膨胀区外、但身子放不下”的缝隙里穿过去
		for cell in used:
			if blocked.has(cell):
				continue
			var center := _cell_world(cell)
			if rect.intersects(Rect2(center - half, tile)):
				blocked[cell] = true
	return blocked


## 给紧邻障碍的走格加权重：A* 会更愿意绕到开阔地，而不是贴着墙边走
func _apply_clearance_weights() -> void:
	var dirs8 := [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	var dirs4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cell in _id_by_cell:
		var near := false
		for d in dirs8:
			if not _id_by_cell.has(cell + d):
				near = true
				break
		# 高低台边缘对地面单位来说也算墙，但楼梯口不算
		if not near:
			for d in dirs4:
				var n: Vector2i = cell + d
				if not _id_by_cell.has(n):
					continue
				if _is_high(n) == _is_high(cell):
					continue
				if _stair_cells.has(cell) or _stair_cells.has(n):
					continue
				near = true
				break
		var weight := NEAR_OBSTACLE_WEIGHT if near else 1.0
		if _water_cells.has(cell):
			weight *= WATER_WEIGHT_SCALE
		_astar.set_point_weight_scale(_id_by_cell[cell], weight)


func _tower_rect(tower: Node2D) -> Rect2:
	for child in tower.get_children():
		if child is CollisionShape2D and child.shape is RectangleShape2D:
			var shape := child.shape as RectangleShape2D
			var center: Vector2 = (child as Node2D).global_position
			return Rect2(center - shape.size * 0.5, shape.size)
	return Rect2()


func _cell_world(cell: Vector2i) -> Vector2:
	return _ground.to_global(_ground.map_to_local(cell))


func _world_cell(pos: Vector2) -> Vector2i:
	return _ground.local_to_map(_ground.to_local(pos))


## 把折线拉直成尽量少、可任意角度的线段
func _string_pull(raw: PackedVector2Array) -> PackedVector2Array:
	if raw.size() <= 2:
		return raw
	var out := PackedVector2Array()
	out.append(raw[0])
	var i := 0
	while i < raw.size() - 1:
		var j := raw.size() - 1
		while j > i + 1:
			var far := raw[i].distance_to(raw[j]) > MAX_PULL_DIST
			if not far and _line_clear(raw[i], raw[j]):
				break
			j -= 1
		out.append(raw[j])
		i = j
	return out


func _line_clear(a: Vector2, b: Vector2) -> bool:
	var start_cell := _world_cell(a)
	var end_cell := _world_cell(b)
	# 楼梯斜线整段放行，单位直接沿对角线走
	if _stair_diagonal_lookup.get(start_cell) == end_cell:
		return true
	var delta := b - a
	var dist := delta.length()
	if dist <= 0.01:
		return true
	var steps := int(ceil(dist / 8.0))

	# 第一遍只查中轴：会穿墙的候选线立刻淘汰，省掉大量垂直采样
	var prev := start_cell
	for i in range(1, steps + 1):
		var p := a + delta * (float(i) / float(steps))
		if not _pos_walkable(p):
			return false
		var cell := _world_cell(p)
		if cell != prev:
			if _is_high(cell) != _is_high(prev):
				return false
			prev = cell

	# 第二遍再查通行宽度。只查最外侧一点会漏掉石头拐角：线可能擦着角走，
	# 单位撞上去原地抖动；沿垂直方向多点采样，保证整条线都不贴障碍。
	var perp := Vector2(-delta.y, delta.x).normalized()
	for i in range(1, steps + 1):
		var p := a + delta * (float(i) / float(steps))
		var cell := _world_cell(p)
		for side in [-1.0, 1.0]:
			for reach in [12.0, 24.0, PATH_CLEARANCE]:
				var q: Vector2 = p + perp * reach * side
				if not _pos_walkable(q):
					return false
				if _is_high(_world_cell(q)) != _is_high(cell):
					return false
	return true


func _is_high(cell: Vector2i) -> bool:
	return _high_cells.has(cell)


## 是否站在高台顶面（不含楼梯格）；用于单位绘制层级
func is_exposed_high(pos: Vector2) -> bool:
	if _ground == null:
		return false
	var cell := _world_cell(pos)
	return _high_cells.has(cell) and not _stair_cells.has(cell)


## 世界坐标是否在可涉水的水面格上
func is_water(pos: Vector2) -> bool:
	if _ground == null:
		return false
	return _water_cells.has(_world_cell(pos))


## 离指定位置最近的干燥可站立点；不在水里时原样返回
func nearest_dry_point(pos: Vector2, max_radius := 10) -> Vector2:
	if not _built or _ground == null:
		return pos
	var origin := _world_cell(pos)
	if not _water_cells.has(origin):
		return pos
	var origin_id = _id_by_cell.get(origin)
	if origin_id == null:
		return pos
	for r in range(1, max_radius + 1):
		var best := Vector2i(-1, -1)
		var best_dist := INF
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := origin + Vector2i(dx, dy)
				if _water_cells.has(c):
					continue
				if _is_high(c) != _is_high(origin):
					continue
				var id = _id_by_cell.get(c)
				if id == null or _astar.is_point_disabled(id):
					continue
				var p := _cell_world(c)
				if _in_blocked_rect(p):
					continue
				# 只选真正走得过去的岸，避免指到被石头/高台隔开的干地
				if _astar.get_id_path(origin_id, id).is_empty():
					continue
				var d := p.distance_squared_to(pos)
				if d < best_dist:
					best_dist = d
					best = c
		if best.x >= 0:
			return _cell_world(best)
	return pos


## 世界坐标是否在普通草地/高台草地上；楼梯、水面和障碍格不算
func is_grass(pos: Vector2) -> bool:
	if _ground == null:
		return false
	var cell := _world_cell(pos)
	if _water_cells.has(cell) or _stair_cells.has(cell):
		return false
	if _wall_cells.has(cell) or _stone_cells.has(cell):
		return false
	return _id_by_cell.has(cell)


## 世界坐标处是否为会挡住地面圈的高台地形（顶面/墙面，石头/金矿不算）
func is_elevated_terrain(pos: Vector2) -> bool:
	if _ground == null:
		return false
	var cell := _world_cell(pos)
	if _high_cells.has(cell):
		return true
	return _wall_cells.has(cell) and not _stone_cells.has(cell) and not _mine_cells.has(cell)


## 两点之间是否存在真正的 A* 路径；用于判断矿工能否走到矿边
func is_reachable(from: Vector2, to: Vector2) -> bool:
	if not _built or _id_by_cell.is_empty():
		return false
	var from_id := _astar.get_closest_point(from)
	var to_id := _astar.get_closest_point(to)
	if from_id < 0 or to_id < 0:
		return false
	return not _astar.get_id_path(from_id, to_id).is_empty()


## 单位附近是否有楼梯格；用于窄楼梯处临时关闭单位间碰撞
func is_near_stair(pos: Vector2, cell_radius := 1) -> bool:
	if _stair_cells.is_empty() or _ground == null:
		return false
	var cell := _world_cell(pos)
	for dx in range(-cell_radius, cell_radius + 1):
		for dy in range(-cell_radius, cell_radius + 1):
			if _stair_cells.has(cell + Vector2i(dx, dy)):
				return true
	return false


## 编队目标若落在楼梯或不可走格上，返回附近可走格的格心
func resolve_open_goal(pos: Vector2, radius := 2) -> Vector2:
	if not _built or _ground == null:
		return pos
	var cell := _world_cell(pos)
	for r in range(radius + 1):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: Vector2i = cell + Vector2i(dx, dy)
				if _stair_cells.has(c):
					continue
				var id = _id_by_cell.get(c)
				if id != null and not _astar.is_point_disabled(id):
					return _cell_world(c)
	return pos


## 世界坐标是否可站立（不在石头/墙/临时障碍里）；寻路未就绪时按可走处理
func is_walkable_point(pos: Vector2) -> bool:
	if not _built or _ground == null:
		return true
	return _pos_walkable(pos)


func _pos_walkable(pos: Vector2) -> bool:
	var cell := _world_cell(pos)
	var id = _id_by_cell.get(cell)
	if id == null:
		return false
	if _disabled_now.has(id):
		return false
	return not _in_blocked_rect(pos)
