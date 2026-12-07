extends Node
## 基于地面 TileMap 的 A* 寻路。塔等静态建筑会作为障碍，
## 调用时也可以把附近的其它单位临时标成障碍，让士兵绕开同伴。

const UNIT_CLEARANCE := 34.0
const DYNAMIC_BLOCK_RADIUS := 52.0
## 拉直路径时给单位半径留的边距
const PATH_CLEARANCE := 22.0
## 水面在寻路里的额外代价，避免单位无谓地涉水
const WATER_WEIGHT_SCALE := 2.0

## 土路图集源 id（ground 图层 TileSet 里 source 1 = 土路）
const PATH_SOURCE_ID := 1
## 敌方路网在每座塔周围额外放行的格数（给"走出城门"留空间）
const TOWER_AREA_RADIUS := 3
## 敌方路网里非小径、非高台格的额外代价
const ENEMY_GRASS_WEIGHT := 2.0
## 敌方涉水的代价：能走，但极不情愿
const ENEMY_WATER_WEIGHT := 12.0
## 地形移动倍率：小径 1.0，草地 -35%，水面 -80%
const GRASS_SPEED_FACTOR := 0.65
const WATER_SPEED_FACTOR := 0.2

var _astar := AStar2D.new()
## 敌方专用图：只含小径 / 高台 / 楼梯 / 塔周圈
var _astar_enemy := AStar2D.new()
var _ground: TileMapLayer
var _id_by_cell := {}
var _id_by_cell_enemy := {}
var _blocked_rects: Array[Rect2] = []
var _high_cells := {}
var _stair_cells := {}
var _wall_cells := {}
var _stone_cells := {}
var _mine_cells := {}
var _water_cells := {}
var _stair_diagonals: Array = []
var _stair_diagonal_lookup := {}
var _built := false


func _ready() -> void:
	add_to_group("pathfinder")
	await get_tree().process_frame
	_build()


## blockers: 世界坐标列表，附近格子会临时禁用
func find_path(from: Vector2, to: Vector2, blockers: Array = [], for_enemy := false) -> PackedVector2Array:
	var astar := _astar_enemy if for_enemy else _astar
	var by_cell := _id_by_cell_enemy if for_enemy else _id_by_cell
	if not _built or by_cell.is_empty():
		return PackedVector2Array([to])

	# 起点和终点永远不能被禁用，否则 A* 直接失败、退化成直线
	var start_id := astar.get_closest_point(from)
	var goal_id := astar.get_closest_point(to)
	var disabled: Array[int] = []
	for pos in blockers:
		var cell := _world_cell(pos)
		var id = by_cell.get(cell)
		if id == null or id == start_id or id == goal_id:
			continue
		if not astar.is_point_disabled(id):
			astar.set_point_disabled(id, true)
			disabled.append(id)

	var result := _path_points(from, to, for_enemy)

	for id in disabled:
		astar.set_point_disabled(id, false)
	return result


func _path_points(from: Vector2, to: Vector2, for_enemy := false) -> PackedVector2Array:
	var astar := _astar_enemy if for_enemy else _astar
	var by_cell := _id_by_cell_enemy if for_enemy else _id_by_cell
	var from_id := astar.get_closest_point(from)
	var to_id := astar.get_closest_point(to)
	if from_id < 0 or to_id < 0:
		return PackedVector2Array([to])

	var ids := astar.get_id_path(from_id, to_id)
	if ids.is_empty():
		return PackedVector2Array([to])

	var points := PackedVector2Array()
	for id in ids:
		points.append(astar.get_point_position(id))

	# 去掉起点所在格的格心，避免单位先往回走
	if points.size() > 1 and _world_cell(from) == _world_cell(points[0]):
		points.remove_at(0)

	# 目标点所在格可走、且目标点本身不贴建筑时，用精确坐标替换最后一个路点
	var goal_cell := _world_cell(to)
	var goal_id = by_cell.get(goal_cell)
	if goal_id != null and not astar.is_point_disabled(goal_id) and not _in_blocked_rect(to):
		if points.is_empty():
			points.append(to)
		else:
			points[points.size() - 1] = to

	# 用实际位置做起点拉直路径，得到任意角度的线段
	var raw := PackedVector2Array([from])
	raw.append_array(points)
	# 敌方路径不做拉直：拉直会抄近路穿过草地，破坏"只走小径"
	if for_enemy:
		return raw
	var pulled := _string_pull(raw)
	if pulled.size() > 0 and pulled[0].distance_to(from) < 0.5:
		pulled.remove_at(0)
	return pulled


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
	# 数据来源：优先手绘地图的 MapNav，找不到才退回旧的程序化生成器
	var nav_source := scene.get_node_or_null("MapNav")
	if nav_source == null:
		nav_source = scene.get_node_or_null("MapGenerator")
	if nav_source != null and nav_source.has_method("get_nav_data"):
		nav = nav_source.get_nav_data()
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
		if _water_cells.has(cell):
			_astar.set_point_weight_scale(id, WATER_WEIGHT_SCALE)

	_connect_graph(_astar, _id_by_cell)

	# 楼梯斜线：外侧地面格和内侧高台格直连，单位沿对角线上下
	for pair in _stair_diagonals:
		var low: Vector2i = pair[0]
		var high: Vector2i = pair[1]
		if not _id_by_cell.has(low) or not _id_by_cell.has(high):
			continue
		_stair_diagonal_lookup[low] = high
		_stair_diagonal_lookup[high] = low
		_astar.connect_points(_id_by_cell[low], _id_by_cell[high])

	_build_enemy_graph(cells, blocked)

	_built = true


## 把同一张图里同层的相邻格连起来（斜向必须两侧都通）
func _connect_graph(astar: AStar2D, by_cell: Dictionary) -> void:
	var offsets := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]
	for cell in by_cell:
		for d in offsets:
			var neighbor: Vector2i = cell + d
			if not by_cell.has(neighbor):
				continue
			if d.x != 0 and d.y != 0:
				var side_a: Vector2i = cell + Vector2i(d.x, 0)
				var side_b: Vector2i = cell + Vector2i(0, d.y)
				if not by_cell.has(side_a) or not by_cell.has(side_b):
					continue
				if _is_high(cell) != _is_high(neighbor):
					continue
				if _is_high(side_a) != _is_high(cell) or _is_high(side_b) != _is_high(cell):
					continue
			elif _is_high(cell) != _is_high(neighbor):
				continue
			astar.connect_points(by_cell[cell], by_cell[neighbor])


## 敌方路网 = 小径 + 高台 + 楼梯 + 塔周围 TOWER_AREA_RADIUS 格 + 水面（代价很高）
## 水只作为"必要时能趟过去"的兜底，平时 A* 会优先走小径
func _build_enemy_graph(all_cells: Dictionary, blocked: Dictionary) -> void:
	var near_tower := {}
	for b in get_tree().get_nodes_in_group("blocking_building"):
		if not (b is Node2D):
			continue
		var center := _world_cell((b as Node2D).global_position)
		for dx in range(-TOWER_AREA_RADIUS, TOWER_AREA_RADIUS + 1):
			for dy in range(-TOWER_AREA_RADIUS, TOWER_AREA_RADIUS + 1):
				near_tower[center + Vector2i(dx, dy)] = true

	var enemy_cells := {}
	for cell in all_cells:
		if blocked.has(cell):
			continue
		if _is_path_cell(cell) or _high_cells.has(cell) or _stair_cells.has(cell) \
				or _water_cells.has(cell) or near_tower.has(cell):
			enemy_cells[cell] = true

	for cell in enemy_cells:
		var id := _astar_enemy.get_available_point_id()
		_astar_enemy.add_point(id, _cell_world(cell))
		_id_by_cell_enemy[cell] = id
		# 小径和高台不额外加代价；水最贵，塔周圈的草地次之
		if _water_cells.has(cell):
			_astar_enemy.set_point_weight_scale(id, ENEMY_WATER_WEIGHT)
		elif not (_is_path_cell(cell) or _high_cells.has(cell)):
			_astar_enemy.set_point_weight_scale(id, ENEMY_GRASS_WEIGHT)

	_connect_graph(_astar_enemy, _id_by_cell_enemy)

	# 楼梯斜线也要在敌方图里连通
	for pair in _stair_diagonals:
		var low: Vector2i = pair[0]
		var high: Vector2i = pair[1]
		if not _id_by_cell_enemy.has(low) or not _id_by_cell_enemy.has(high):
			continue
		_astar_enemy.connect_points(_id_by_cell_enemy[low], _id_by_cell_enemy[high])


## 格子是否属于土路
func _is_path_cell(cell: Vector2i) -> bool:
	if _ground == null:
		return false
	return _ground.get_cell_source_id(cell) == PATH_SOURCE_ID


## 世界坐标是否踩在小径上
func is_path(pos: Vector2) -> bool:
	if _ground == null:
		return false
	return _is_path_cell(_world_cell(pos))


## 世界坐标是否在高层（高台）上
func is_high_pos(pos: Vector2) -> bool:
	if _ground == null:
		return false
	return _high_cells.has(_world_cell(pos))


## 某点对某阵营的移动速度倍率
func terrain_speed_factor(pos: Vector2, for_enemy := false) -> float:
	if _ground == null:
		return 1.0
	var cell := _world_cell(pos)
	if _is_path_cell(cell):
		return 1.0
	if _water_cells.has(cell):
		return WATER_SPEED_FACTOR
	# 高台对敌方视同通路，我方按草地减速
	if _high_cells.has(cell):
		return 1.0 if for_enemy else GRASS_SPEED_FACTOR
	return GRASS_SPEED_FACTOR


## 地图可走区域的世界矩形
func map_world_rect() -> Rect2:
	if _ground == null or _ground.tile_set == null:
		return Rect2()
	var used := _ground.get_used_rect()
	var tile := Vector2(_ground.tile_set.tile_size)
	return Rect2(
		_ground.global_position + Vector2(used.position) * tile,
		Vector2(used.size) * tile)


## 把目标点夹在地图内（留一点边距）。
## 地图外圈没有任何碰撞，靠这个防止单位被 AI 的逃跑/寻路兜底带出地图。
func clamp_to_map(pos: Vector2, margin := 28.0) -> Vector2:
	var r := map_world_rect()
	if r.size == Vector2.ZERO:
		return pos
	var inner := r.grow(-margin)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return r.get_center()
	return Vector2(
		clampf(pos.x, inner.position.x, inner.end.x),
		clampf(pos.y, inner.position.y, inner.end.y))


## 重建整张图。建筑被摧毁 / 被占领后调用，让障碍立即生效或解除。
func rebuild() -> void:
	if _ground == null:
		return
	_astar.clear()
	_astar_enemy.clear()
	_id_by_cell.clear()
	_id_by_cell_enemy.clear()
	_blocked_rects.clear()
	_stair_diagonal_lookup.clear()
	_built = false
	_build()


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
	for tower in get_tree().get_nodes_in_group("blocking_building"):
		if not (tower is Node2D):
			continue
		var rect := _tower_rect(tower as Node2D)
		if rect.size == Vector2.ZERO:
			continue
		rect = rect.grow(UNIT_CLEARANCE)
		_blocked_rects.append(rect)
		for cell in used:
			if rect.has_point(_cell_world(cell)):
				blocked[cell] = true
	return blocked


func _tower_rect(tower: Node2D) -> Rect2:
	for child in tower.get_children():
		if not (child is CollisionShape2D):
			continue
		var cs := child as CollisionShape2D
		var center: Vector2 = cs.global_position
		if cs.shape is RectangleShape2D:
			var shape := cs.shape as RectangleShape2D
			return Rect2(center - shape.size * 0.5, shape.size)
		if cs.shape is CircleShape2D:
			var r := (cs.shape as CircleShape2D).radius
			return Rect2(center - Vector2(r, r), Vector2(r, r) * 2.0)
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
		while j > i + 1 and not _line_clear(raw[i], raw[j]):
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
	var perp := Vector2(-delta.y, delta.x).normalized()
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
		for side in [-1.0, 1.0]:
			var q: Vector2 = p + perp * PATH_CLEARANCE * side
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


## 世界坐标是否在普通草地/高台草地上；楼梯、水面和障碍格不算
func is_grass(pos: Vector2) -> bool:
	if _ground == null:
		return false
	var cell := _world_cell(pos)
	if _water_cells.has(cell) or _stair_cells.has(cell):
		return false
	if _wall_cells.has(cell) or _stone_cells.has(cell) or _mine_cells.has(cell):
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
func is_reachable(from: Vector2, to: Vector2, for_enemy := false) -> bool:
	var astar := _astar_enemy if for_enemy else _astar
	var by_cell := _id_by_cell_enemy if for_enemy else _id_by_cell
	if not _built or by_cell.is_empty():
		return false
	var from_id := astar.get_closest_point(from)
	var to_id := astar.get_closest_point(to)
	if from_id < 0 or to_id < 0:
		return false
	return not astar.get_id_path(from_id, to_id).is_empty()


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


func _pos_walkable(pos: Vector2) -> bool:
	var cell := _world_cell(pos)
	var id = _id_by_cell.get(cell)
	if id == null:
		return false
	if _astar.is_point_disabled(id):
		return false
	return not _in_blocked_rect(pos)
