extends Node
## 随机地图生成：整张地图先铺满草地，再盖高台草地和南侧岩壁。
## 地面用左侧草组；高台顶部用右侧上半部分的 4x4 草组，按四邻选块。
## 每块南边草地下面按缺失方向放一排对应岩块；岩壁只有一排，楼梯固定 1x2。

const TOWER_SCENE := preload("res://tower.tscn")
const ENEMY_CASTLE_SCENE := preload("res://enemy_castle.tscn")
const BUSH_TEXTURES := [
	preload("res://graphics/decorations/bushes/Bushe1.png"),
	preload("res://graphics/decorations/bushes/Bushe2.png"),
	preload("res://graphics/decorations/bushes/Bushe3.png"),
	preload("res://graphics/decorations/bushes/Bushe4.png"),
]
const ROCK_TEXTURES := [
	preload("res://graphics/decorations/rocks/Rock1.png"),
	preload("res://graphics/decorations/rocks/Rock2.png"),
	preload("res://graphics/decorations/rocks/Rock3.png"),
	preload("res://graphics/decorations/rocks/Rock4.png"),
]
const GOLD_STONE_TEXTURES := [
	preload("res://graphics/decorations/gold/GoldStone1.png"),
	preload("res://graphics/decorations/gold/GoldStone2.png"),
	preload("res://graphics/decorations/gold/GoldStone3.png"),
	preload("res://graphics/decorations/gold/GoldStone4.png"),
	preload("res://graphics/decorations/gold/GoldStone5.png"),
	preload("res://graphics/decorations/gold/GoldStone6.png"),
]
const WATER_TEXTURE := preload("res://graphics/Tileset/Water Background color.png")
const WATER_ROCK_TEXTURES := [
	preload("res://graphics/decorations/water/WaterRock1.png"),
	preload("res://graphics/decorations/water/WaterRock2.png"),
	preload("res://graphics/decorations/water/WaterRock3.png"),
	preload("res://graphics/decorations/water/WaterRock4.png"),
]
## 树丛贴图是 8 帧横条，每帧 128x128
const BUSH_FRAME_SIZE := 128
const BUSH_FRAME_COUNT := 8
const BUSH_SCALE := 1.15
const TARGET_RIVER_AREA := 560
const MAX_RIVER_PATH_LEN := 300
## 随机生成的密度基准：60x60。地图更大时各类数量按面积等比例放大
const GEN_REFERENCE_AREA := 60 * 60
const RIVER_PATH_SEPARATION := 7.0
const RELAXED_RIVER_SEPARATION := 3.5
const CASTLE_WATER_RADIUS := 6.0

## 地面用的纯草地切片（左侧大片草地的内部）
const GRASS_REGION := Rect2i(36, 36, 64, 64)

## 高台边缘碰撞条厚度（世界像素）
const COLLISION_THICKNESS := 8.0
## 两座金矿中心之间至少相隔的格数，避免矿堆挤在一起
const GOLD_MIN_SPACING := 6

## 岩壁只有一排
const WALL_TOP_LEFT := Vector2i(5, 4)
const WALL_TOP_MID := Vector2i(6, 4)
const WALL_TOP_RIGHT := Vector2i(7, 4)
const WALL_TOP_SINGLE := Vector2i(8, 4)

## 1x2 斜坡块：左楼梯取左列，右楼梯取右列
const RAMP_LEFT_TOP := Vector2i(0, 4)
const RAMP_LEFT_BOTTOM := Vector2i(0, 5)
const RAMP_RIGHT_TOP := Vector2i(3, 4)
const RAMP_RIGHT_BOTTOM := Vector2i(3, 5)
## 两块草三角合成的 L/U 完整矩形，放在图集第 4 列空白处
const STAIR_MID_LEFT := Vector2i(4, 0)
const STAIR_MID_RIGHT := Vector2i(4, 1)

enum Kind { GROUND, WALL }

## 高台类型数量范围：极小 / 细长 / 普通
const TINY_PLATEAU_MIN := 1
const TINY_PLATEAU_MAX := 3
const ELONGATED_PLATEAU_MIN := 1
const ELONGATED_PLATEAU_MAX := 3
const NORMAL_PLATEAU_MIN := 5
const NORMAL_PLATEAU_MAX := 10
## 小概率把高台轮廓再挖成“沙漏型”
const HOURGLASS_CHANCE := 0.06
## 拦河石：尝试概率、同一条石带最多连续几块、从河心向两岸最多探多少格、只留一个缺口时用单缺口
const RIVER_STONE_BAR_CHANCE := 0.8
const RIVER_BAR_MAX_RUN := 5
const RIVER_BAR_MAX_SPAN := 12
const RIVER_BAR_SINGLE_GAP_CHANCE := 0.6
## 湖心石数量 = 水域格数 / 每格所需石头数，并夹在上下限之间
const WATER_STONE_AREA_PER_STONE := 22
const WATER_STONE_MIN := 2
const WATER_STONE_MAX := 18

@export var map_width := 60
@export var map_height := 60
@export var plateau_min_width := 10
@export var plateau_max_width := 20
@export var plateau_min_height := 8
@export var plateau_max_height := 12
@export_range(0.0, 1.0, 0.05) var ramp_chance := 0.8
@export var castle_clear_radius := 4
## 金矿堆总数；左右半场配对生成、纵向铺开，多出的一座给玩家半场，略微利好玩家
@export var gold_cluster_count := 9
## 地图上生成的中立可占领塔楼数量
@export var neutral_tower_count := 3
## 0 = 每次随机；非 0 = 固定种子，方便复现
@export var rng_seed := 0
## false = 使用已烘焙进场景的地图瓦片和 baked_nav_path 导航数据，不再重新生成
@export var generate_on_start := true
## 烘焙地图时导出的导航数据（JSON），换机器后寻路仍然可用
@export_file("*.json") var baked_nav_path := ""
## 主菜单背景等纯展示用途：不生成城堡、中立塔和地形碰撞
@export var decor_only := false

var plateaus_made := 0
var ramps_made := 0
var carved_passages := 0

var _ground: TileMapLayer
var _tower_root: Node2D
var _cells: Array = []
var _wall_tiles := {}
var _top_tiles := {}
var _rock_cells := {}
var _masked_stair_cells := {}
var _stair_bg := {}
var _stair_cells := {}
var _stair_top_cells := {}
var _original_u_cells := {}
var _wall_stair_cells := {}
var _occluder_g := {}
## 每个楼梯格草地朝向（朝高台内侧），用于决定旁边 G 的边缘样式
var _stair_grass_dir := {}
var _stair_links := {}
var _stair_open_edges := {}
var _stair_diagonals: Array = []
var _plateaus: Array[Rect2i] = []
var _plateau_cells := {}
var _stone_cells := {}
var _rock_offsets := {}
var _mine_cells := {}
var _mine_offsets := {}
var _mine_outward := {}
var _bush_cells := {}
var _neutral_tower_cells := {}
var _water_cells := {}
var _water_stone_cells := {}
var _castle_water_cells := {}
var _lake_groups: Array = []
var _river_area := 0
var _river_path_points: Array[Vector2i] = []
var _river_path_len := 0
var _river_clearance := 0
var _river_fill_area := 0
var _water_source := -1
var _bush_frames: Array = []
var _water_rock_frames: Array = []
var _decor_root: Node2D
var _grass_source := -1
var _stair_mask_source := -1
var _shore_source := -1
var _stair_mask_image: Image
var _baked_nav := {}
var _rng := RandomNumberGenerator.new()
var _area_scale := 1.0
var _linear_scale := 1.0
var _target_river_area := TARGET_RIVER_AREA
var _max_river_path_len := MAX_RIVER_PATH_LEN
var _max_river_candidate_len := 500
var _river_short_path := 150
var _river_full_area := 950
var _river_avoid_water := false

## 楼梯蒙版导出的 PNG；由 tools/bake_map.tscn 首次烘焙时生成，之后直接复用
const STAIR_MASK_TEXTURE_PATH := "res://graphics/Tileset/tilemap_stair_mask.png"


func _ready() -> void:
	_ground = get_parent().get_node_or_null("ground") as TileMapLayer
	_tower_root = get_parent().get_node_or_null("tower_in") as Node2D
	if _ground == null or _ground.tile_set == null:
		push_error("MapGenerator: 找不到 ground 或 ground 没有 TileSet")
		return

	if not generate_on_start:
		_restore_baked_groups(get_parent())
		_load_baked_nav()
		return

	# 场景里已有上一次烘焙出来的世界节点，等实例化结束后再清掉重生成
	if get_parent().has_node("terrain_base"):
		_rebuild_baked.call_deferred()
		return

	_generate()


func _rebuild_baked() -> void:
	await get_tree().process_frame
	_clear_baked_world()
	_generate()


## 数量按地图面积相对 60x60 基准放大；at_least=0 时允许缩到 0
func _scaled_count(n: int, at_least := 1) -> int:
	return maxi(at_least, roundi(float(n) * _area_scale))


func _generate() -> void:
	var started := Time.get_ticks_msec()
	if rng_seed == 0:
		_rng.randomize()
	else:
		_rng.seed = rng_seed
	_area_scale = float(map_width * map_height) / float(GEN_REFERENCE_AREA)
	_linear_scale = sqrt(_area_scale)
	_target_river_area = int(round(TARGET_RIVER_AREA * _area_scale))
	_max_river_path_len = int(round(MAX_RIVER_PATH_LEN * _linear_scale))
	_max_river_candidate_len = int(round(500.0 * _linear_scale))
	_river_short_path = int(round(150.0 * _linear_scale))
	_river_full_area = int(round(950.0 * _area_scale))
	print("MapGenerator: seed=", _rng.seed, " size=", map_width, "x", map_height,
		" scale=", _area_scale)

	_init_cells()

	var mid_y := int(map_height / 2)
	var left := Vector2i(4, mid_y + _rng.randi_range(-2, 2))
	var right := Vector2i(map_width - 5, mid_y + _rng.randi_range(-2, 2))

	_place_water(left, right)
	_place_plateaus(left, right)
	_clear_castle_area(left)
	_clear_castle_area(right)
	_connect_castles(left, right)

	# 装饰和单位挂在同一个 Y 排序父节点下，才能像草丛一样按脚底位置互相遮挡
	_decor_root = get_parent() as Node2D
	_place_stones(left, right)
	_place_water_stones()
	_place_gold_mines(left, right)
	_place_bushes(left, right)
	if not decor_only:
		_place_neutral_towers(left, right)

	# 所有楼梯都放完后统一重算高台顶部草块纹理
	_refresh_plateau_top_tiles()
	_refresh_stair_backgrounds()
	_build_occluder_g()
	_paint()
	if not decor_only:
		_place_castles(left, right)
		_build_collision()
	print("MapGenerator: plateaus=", plateaus_made, " ramps=", ramps_made,
		" carved=", carved_passages, " wall_cells=", _wall_tiles.size(),
		" gold_mines=", _mine_cells.size(), " neutral_towers=", _neutral_tower_cells.size(),
		" ms=", Time.get_ticks_msec() - started)


# ---------- 烘焙数据 ----------

## 把当前生成结果里的导航格保存成 JSON，烘焙后的场景运行时不重新生成也能寻路
func save_baked_nav(path: String) -> void:
	var nav := get_nav_data()
	var data := {
		"map_width": map_width,
		"map_height": map_height,
		"plateau": _cells_to_json(nav.get("plateau", {})),
		"stairs": _cells_to_json(nav.get("stairs", {})),
		"walls": _cells_to_json(nav.get("walls", {})),
		"stones": _cells_to_json(nav.get("stones", {})),
		"mines": _cells_to_json(nav.get("mines", {})),
		"water": _cells_to_json(nav.get("water", {})),
		"stair_links": _links_to_json(nav.get("stair_links", {})),
		"stair_diagonals": _pairs_to_json(nav.get("stair_diagonals", [])),
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("MapGenerator: 无法写入导航数据 " + path)
		return
	f.store_string(JSON.stringify(data))
	f.close()
	print("MapGenerator: 导航数据已保存 -> ", path)


## 楼梯蒙版第一次烘焙时导出成 PNG，之后图集直接引用它
func save_stair_mask_png(path: String) -> bool:
	if _stair_mask_image == null or _stair_mask_image.is_empty():
		return false
	return _stair_mask_image.save_png(path) == OK


## 运行时加的组不会被 PackedScene 存盘，烘焙后按 metadata 补回来
func _restore_baked_groups(node: Node) -> void:
	if node.has_meta("map_bush"):
		node.add_to_group("bush")
	if node.has_meta("map_gold_mine"):
		node.add_to_group("gold_mines")
	for child in node.get_children():
		_restore_baked_groups(child)


func _load_baked_nav() -> void:
	_baked_nav = {}
	if baked_nav_path.is_empty() or not FileAccess.file_exists(baked_nav_path):
		push_error("MapGenerator: 找不到烘焙导航数据 " + baked_nav_path)
		return
	var f := FileAccess.open(baked_nav_path, FileAccess.READ)
	if f == null:
		push_error("MapGenerator: 无法读取烘焙导航数据 " + baked_nav_path)
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("MapGenerator: 烘焙导航数据格式错误")
		return
	map_width = int(parsed.get("map_width", map_width))
	map_height = int(parsed.get("map_height", map_height))
	_baked_nav = {
		"plateau": _json_to_cells(parsed.get("plateau", [])),
		"stairs": _json_to_cells(parsed.get("stairs", [])),
		"walls": _json_to_cells(parsed.get("walls", [])),
		"stones": _json_to_cells(parsed.get("stones", [])),
		"mines": _json_to_cells(parsed.get("mines", [])),
		"water": _json_to_cells(parsed.get("water", [])),
		"stair_links": _json_to_links(parsed.get("stair_links", [])),
		"stair_diagonals": _json_to_pairs(parsed.get("stair_diagonals", [])),
	}
	print("MapGenerator: 使用烘焙地图 ", map_width, "x", map_height)


func _cells_to_json(cells: Dictionary) -> Array:
	var out := []
	for cell in cells:
		out.append([cell.x, cell.y])
	return out


func _json_to_cells(entries: Array) -> Dictionary:
	var out := {}
	for e in entries:
		out[Vector2i(int(e[0]), int(e[1]))] = true
	return out


func _links_to_json(links: Dictionary) -> Array:
	var out := []
	for cell in links:
		var target: Vector2i = links[cell]
		out.append([cell.x, cell.y, target.x, target.y])
	return out


func _json_to_links(entries: Array) -> Dictionary:
	var out := {}
	for e in entries:
		out[Vector2i(int(e[0]), int(e[1]))] = Vector2i(int(e[2]), int(e[3]))
	return out


func _pairs_to_json(pairs: Array) -> Array:
	var out := []
	for pair in pairs:
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		out.append([a.x, a.y, b.x, b.y])
	return out


func _json_to_pairs(entries: Array) -> Array:
	var out := []
	for e in entries:
		out.append([Vector2i(int(e[0]), int(e[1])), Vector2i(int(e[2]), int(e[3]))])
	return out


## 重新生成前清掉上一次烘焙进场景的世界节点
func _clear_baked_world() -> void:
	var parent := get_parent()
	var stale: Array[Node] = []
	for child in parent.get_children():
		if child.name in ["terrain_base", "walls", "plateau_foreground", "decorations", "plateau_collision", "collision", "EnemyCastle"]:
			stale.append(child)
		elif child.has_meta("map_bush") or child.has_meta("map_decor") \
				or child.has_meta("map_neutral_tower") \
				or (child is AnimatedSprite2D and child.is_in_group("bush")):
			stale.append(child)
	for child in stale:
		parent.remove_child(child)
		child.queue_free()
	if _tower_root != null:
		for child in _tower_root.get_children():
			_tower_root.remove_child(child)
			child.queue_free()
	_ground.clear()


# ---------- 地形 ----------

func _init_cells() -> void:
	_cells.clear()
	_wall_tiles.clear()
	_top_tiles.clear()
	_rock_cells.clear()
	_masked_stair_cells.clear()
	_stair_bg.clear()
	_stair_cells.clear()
	_stair_top_cells.clear()
	_original_u_cells.clear()
	_wall_stair_cells.clear()
	_occluder_g.clear()
	_stair_grass_dir.clear()
	_stair_links.clear()
	_stone_cells.clear()
	_rock_offsets.clear()
	_mine_cells.clear()
	_mine_offsets.clear()
	_mine_outward.clear()
	_bush_cells.clear()
	_neutral_tower_cells.clear()
	_water_cells.clear()
	_water_stone_cells.clear()
	_castle_water_cells.clear()
	_lake_groups.clear()
	_stair_open_edges.clear()
	_stair_diagonals.clear()
	_plateaus.clear()
	_plateau_cells.clear()
	for y in map_height:
		var row: Array[int] = []
		row.resize(map_width)
		row.fill(Kind.GROUND)
		_cells.append(row)


## 所有楼梯都放完后统一重算 U 背后是否填墙：
## 后放的楼梯可能压到先放的 U 上方，此时也不该再填墙
func _refresh_stair_backgrounds() -> void:
	for u in _stair_top_cells:
		_stair_bg.erase(u)
	for u in _stair_top_cells:
		_fill_u_bg(u)


## 只有“单位站在原本是 U 或 W 的格子上、南边是高台 G”才需要 G 前景遮挡
func _build_occluder_g() -> void:
	_occluder_g.clear()
	for cell in _top_tiles:
		if _stair_cells.has(cell):
			continue
		var north: Vector2i = cell + Vector2i(0, -1)
		if _original_u_cells.has(north) or _wall_stair_cells.has(north):
			_occluder_g[cell] = true


func _place_plateaus(left: Vector2i, right: Vector2i) -> void:
	var left_zone := _castle_zone(left)
	var right_zone := _castle_zone(right)
	# 先按种子决定这局的高台类型和数量，再按计划逐个生成
	# 高台数量减半：基础数量乘 0.5 后再按地图面积缩放
	var tiny_count := maxi(1, roundi(
		_rng.randi_range(TINY_PLATEAU_MIN, TINY_PLATEAU_MAX) * 0.5 * _area_scale))
	var elongated_count := maxi(1, roundi(
		_rng.randi_range(ELONGATED_PLATEAU_MIN, ELONGATED_PLATEAU_MAX) * 0.5 * _area_scale))
	var normal_count := maxi(1, roundi(
		_rng.randi_range(NORMAL_PLATEAU_MIN, NORMAL_PLATEAU_MAX) * 0.5 * _area_scale))
	var plans: Array[String] = []
	for i in normal_count:
		plans.append("normal")
	for i in tiny_count:
		plans.append("tiny")
	for i in elongated_count:
		plans.append("elongated")
	# 打乱顺序，避免第一座（不放楼梯的那座）总是同一类型
	for i in range(plans.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := plans[i]
		plans[i] = plans[j]
		plans[j] = tmp

	var attempts := 0
	var plan_attempts := 0
	while _plateaus.size() < plans.size() and attempts < 20000:
		attempts += 1
		plan_attempts += 1
		var kind: String = plans[_plateaus.size()]
		var w: int
		var h: int
		if kind == "tiny":
			# 极小：1x1 到 4x4
			w = _rng.randi_range(1, 4)
			h = _rng.randi_range(1, 4)
		elif kind == "elongated":
			# 细长：8-16 x 2-6，横竖随机
			if _rng.randf() < 0.5:
				w = _rng.randi_range(8, 16)
				h = _rng.randi_range(2, 6)
			else:
				w = _rng.randi_range(2, 6)
				h = _rng.randi_range(8, 16)
		else:
			# 普通：10-20 x 8-12；多次放不下时小幅缩小
			var shrink := mini(plan_attempts / 1600, 2)
			w = maxi(_rng.randi_range(plateau_min_width, plateau_max_width) - shrink,
				plateau_min_width)
			h = maxi(_rng.randi_range(plateau_min_height, plateau_max_height) - shrink,
				plateau_min_height)
		# 允许贴到地图内圈边缘，但给南侧的岩壁留一行
		var px := _rng.randi_range(1, maxi(1, map_width - w - 1))
		var py := _rng.randi_range(1, maxi(1, map_height - h - 2))
		# 大幅提高贴边生成概率：高台可以越过地图边界被裁掉一部分（约 10%~25%）
		if plan_attempts < 400 and w >= 4 and h >= 4 and _rng.randf() < 0.5:
			match _rng.randi_range(0, 3):
				0:
					px = -maxi(1, mini(w - 2,
						roundi(w * _rng.randf_range(0.1, 0.25))))
				1:
					px = map_width - w + maxi(1, mini(w - 2,
						roundi(w * _rng.randf_range(0.1, 0.25))))
				2:
					py = -maxi(1, mini(h - 2,
						roundi(h * _rng.randf_range(0.1, 0.25))))
				3:
					py = map_height - h + maxi(1, mini(h - 2,
						roundi(h * _rng.randf_range(0.1, 0.25))))
		var top := Rect2i(px, py, w, h)
		var footprint := _plateau_footprint(top)

		if footprint.grow(1).intersects(left_zone) or footprint.grow(1).intersects(right_zone):
			continue
		if _rect_touches_water(footprint):
			continue

		var overlaps := false
		for other in _plateaus:
			if _plateau_footprint(other).intersects(footprint):
				overlaps = true
				break
		if overlaps:
			continue

		_plateaus.append(top)
		_build_plateau(top)
		plan_attempts = 0

	plateaus_made = _plateaus.size()


## 高台占位 = 顶部 + 左右各留一列给楼梯 + 南面 1 行岩壁
func _plateau_footprint(top: Rect2i) -> Rect2i:
	return Rect2i(top.position.x - 1, top.position.y, top.size.x + 2, top.size.y + 2)


func _rect_touches_water(rect: Rect2i) -> bool:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if _water_cells.has(Vector2i(x, y)):
				return true
	return false


func _castle_zone(center: Vector2i) -> Rect2i:
	return Rect2i(center.x - 5, center.y - 5, 11, 12)


func _build_plateau(top: Rect2i) -> void:
	var south_y := top.end.y - 1

	var shape := _make_top_shape(top, south_y)
	for cell in shape:
		_plateau_cells[cell] = true
		var has_n := shape.has(cell + Vector2i(0, -1))
		var has_s := shape.has(cell + Vector2i(0, 1))
		var has_w := shape.has(cell + Vector2i(-1, 0))
		var has_e := shape.has(cell + Vector2i(1, 0))
		if (has_n and has_s and has_w and has_e) or not has_s:
			_cells[cell.y][cell.x] = Kind.GROUND
		else:
			_cells[cell.y][cell.x] = Kind.WALL

	var column_h := _build_wall(shape)

	# 第一座高台固定不放楼梯；面积不超过 16 的高台也不放
	var stair_cells := {}
	var want_ramp := shape.size() > 16 and _plateaus.size() != 1 \
		and _rng.randf() < ramp_chance
	if want_ramp:
		# 最多尝试 3 条短楼梯 + 2 条长楼梯，左右随机，失败换另一侧
		for i in 3:
			var side := -1 if (_rng.randi() & 1) == 0 else 1
			var placed := _build_stairs(side, shape)
			if placed.is_empty():
				placed = _build_stairs(-side, shape)
			if placed.is_empty():
				break
			stair_cells.merge(placed)
			ramps_made += 1
		for i in 2:
			var side := -1 if (_rng.randi() & 1) == 0 else 1
			var placed := _build_edge_stairs(side, shape)
			if placed.is_empty():
				placed = _build_edge_stairs(-side, shape)
			if placed.is_empty():
				break
			stair_cells.merge(placed)
			ramps_made += 1

	# 顶部草地纹理等所有楼梯（包括补入口时后加的）放完后统一重算。

	# 楼梯 U 也当作墙参与左右端图块选择
	_paint_wall_art(column_h, shape, stair_cells)


## 楼梯上下方向按“空”处理露出边缘；左右只有 U 本身属于高台草地时才算有东西。
## 必须在地图生成末尾、所有补入口楼梯都放完之后调用，否则后加的楼梯下方草块会错纹理。
func _refresh_plateau_top_tiles() -> void:
	for cell in _plateau_cells:
		var n: Vector2i = cell + Vector2i(0, -1)
		var s: Vector2i = cell + Vector2i(0, 1)
		var w: Vector2i = cell + Vector2i(-1, 0)
		var e: Vector2i = cell + Vector2i(1, 0)
		var has_n := _plateau_cells.has(n) and not _stair_cells.has(n)
		var has_s := _plateau_cells.has(s) and not _stair_cells.has(s)
		var has_w := _side_has_ground(w, _plateau_cells, _stair_cells)
		var has_e := _side_has_ground(e, _plateau_cells, _stair_cells)
		_top_tiles[cell] = _edge_atlas(has_n, has_s, has_w, has_e)


## 高台顶部轮廓：矩形削掉北/西/东的随机边缘，南边允许少量凹陷
func _make_top_shape(top: Rect2i, south_y: int) -> Dictionary:
	var shape := {}
	# 贴边高台会越过地图边界，只保留地图内的格子（被裁掉一部分面积）。
	# 越过底边时为南侧岩壁预留最外一圈，保证 G 下面仍然有 W。
	var clip_bottom := top.end.y > map_height
	var bottom_limit := map_height - 1 if clip_bottom else map_height
	for y in range(maxi(0, top.position.y), mini(bottom_limit, top.end.y)):
		for x in range(maxi(0, top.position.x), mini(map_width, top.end.x)):
			shape[Vector2i(x, y)] = true

	# 四角先按椭圆挖除，角部侵蚀更重，轮廓更接近圆形而不是矩形
	_carve_corner_rounding(shape, top)

	# 边缘格按概率侵蚀，并向内逐格延伸：每进一格概率减 10%，直到 0；
	# 只有外侧相邻格已被侵蚀，内侧格才会判定（侵蚀前沿连续）
	for x in range(top.position.x, top.end.x):
		_erode_inward(shape, Vector2i(x, top.position.y), Vector2i(0, 1), 0.4)
	for y in range(top.position.y + 1, south_y):
		_erode_inward(shape, Vector2i(top.position.x, y), Vector2i(1, 0), 0.3)
		_erode_inward(shape, Vector2i(top.end.x - 1, y), Vector2i(-1, 0), 0.3)

	# 南侧左右端缩进后继续向内部延伸
	_erode_inward(shape, Vector2i(top.position.x, south_y), Vector2i(0, -1), 0.5)
	_erode_inward(shape, Vector2i(top.end.x - 1, south_y), Vector2i(0, -1), 0.5)
	# 南边中间也向内侵蚀，制造更多靠上的墙排
	for x in range(top.position.x + 1, top.end.x - 1):
		_erode_inward(shape, Vector2i(x, south_y), Vector2i(0, -1), 0.2)

	# 小概率挖成沙漏型：最窄处比最宽处窄 4 格以上
	if _rng.randf() < HOURGLASS_CHANCE:
		_carve_hourglass(shape, top)

	# 平滑轮廓：去掉只有 1 个相邻格的单格突起，边缘以 1~2 格的段为主
	for i in 2:
		var lonely: Array[Vector2i] = []
		for cell in shape:
			var neighbors := 0
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if shape.has(cell + d):
					neighbors += 1
			if neighbors <= 1:
				lonely.append(cell)
		for cell in lonely:
			shape.erase(cell)

	# 不允许出现甜甜圈式的内部空洞
	_fill_enclosed_holes(shape, top)

	# 极小高台可能被侵蚀空，保底留一格（贴边时也不能落到地图外/岩壁预留行）
	if shape.is_empty():
		var cx := clampi(top.position.x + int(top.size.x * 0.5), 0, map_width - 1)
		var max_cy := map_height - 2 if clip_bottom else map_height - 1
		var cy := clampi(top.position.y + int(top.size.y * 0.5), 0, maxi(0, max_cy))
		shape[Vector2i(cx, cy)] = true
	return shape


## 四个角各挖掉一块带抖动的椭圆，角部进深明显大于边，避免高台都像矩形
func _carve_corner_rounding(shape: Dictionary, top: Rect2i) -> void:
	var w := top.size.x
	var h := top.size.y
	if w < 4 or h < 4:
		return
	var base := minf(float(w), float(h)) * _rng.randf_range(0.25, 0.4)
	for cx_i in 2:
		for cy_i in 2:
			var cx := top.position.x + (w - 1) * cx_i
			var cy := top.position.y + (h - 1) * cy_i
			var rx := minf(base * _rng.randf_range(0.9, 1.25), float(w) * 0.44)
			var ry := minf(base * _rng.randf_range(0.9, 1.25), float(h) * 0.44)
			var phase := _rng.randf_range(0.0, TAU)
			var dir_x := 1 if cx_i == 0 else -1
			var dir_y := 1 if cy_i == 0 else -1
			var bound := int(ceil(maxf(rx, ry)))
			for dx in range(bound + 1):
				for dy in range(bound + 1):
					var nx := float(dx) / maxf(rx, 0.001)
					var ny := float(dy) / maxf(ry, 0.001)
					var ang := atan2(ny, nx)
					var wobble := 1.0 + 0.12 * sin(ang * 3.0 + phase) \
						+ 0.06 * sin(ang * 5.0 + phase * 1.7)
					if nx * nx + ny * ny > wobble * wobble:
						continue
					shape.erase(Vector2i(cx + dir_x * dx, cy + dir_y * dy))


## 从边缘格开始向内侵蚀：起始格按 base_chance，内侧每格概率减 0.1，直到 0。
## 某一格没被侵蚀时前沿立即停止，保证内侧格只有在相邻外侧格已被侵蚀时才判定。
func _erode_inward(shape: Dictionary, start: Vector2i, dir: Vector2i,
		base_chance: float) -> void:
	var cell := start
	var chance := base_chance
	while chance > 0.0 and shape.has(cell):
		if _rng.randf() >= chance:
			break
		shape.erase(cell)
		cell += dir
		chance -= 0.1


## 把被高台包住、与外界不连通的空格重新填成高台，避免甜甜圈式中间空洞
func _fill_enclosed_holes(shape: Dictionary, top: Rect2i) -> void:
	var min_cell := Vector2i(maxi(0, top.position.x - 1), maxi(0, top.position.y - 1))
	var max_cell := Vector2i(mini(map_width - 1, top.end.x),
		mini(map_height - 1, top.end.y))
	var outside := {}
	var queue: Array[Vector2i] = []
	for x in range(min_cell.x, max_cell.x + 1):
		var a := Vector2i(x, min_cell.y)
		var b := Vector2i(x, max_cell.y)
		if not shape.has(a) and not outside.has(a):
			outside[a] = true
			queue.append(a)
		if not shape.has(b) and not outside.has(b):
			outside[b] = true
			queue.append(b)
	for y in range(min_cell.y, max_cell.y + 1):
		var a := Vector2i(min_cell.x, y)
		var b := Vector2i(max_cell.x, y)
		if not shape.has(a) and not outside.has(a):
			outside[a] = true
			queue.append(a)
		if not shape.has(b) and not outside.has(b):
			outside[b] = true
			queue.append(b)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in dirs:
			var n: Vector2i = c + d
			if n.x < min_cell.x or n.x > max_cell.x or n.y < min_cell.y or n.y > max_cell.y:
				continue
			if shape.has(n) or outside.has(n):
				continue
			outside[n] = true
			queue.append(n)
	for y in range(min_cell.y, max_cell.y + 1):
		for x in range(min_cell.x, max_cell.x + 1):
			var c := Vector2i(x, y)
			if not shape.has(c) and not outside.has(c):
				shape[c] = true


## 沙漏型轮廓：把中段某一行/列从两端削到比最宽处窄 4~6 格
func _carve_hourglass(shape: Dictionary, top: Rect2i) -> void:
	if top.size.x < 6 or top.size.y < 6:
		return
	var horizontal := top.size.x >= top.size.y
	var spans := {}
	var max_span := 0
	for cell in shape:
		var key: int = cell.y if horizontal else cell.x
		var n := int(spans.get(key, 0)) + 1
		spans[key] = n
		max_span = maxi(max_span, n)
	if max_span < 6:
		return
	var target := maxi(2, max_span - _rng.randi_range(4, 6))
	var keys: Array = spans.keys()
	keys.sort()
	var lo := int(keys.size() / 3)
	var hi := maxi(lo, int(keys.size() * 2 / 3) - 1)
	var pick: int = int(keys[_rng.randi_range(lo, hi)])
	var line_cells: Array[Vector2i] = []
	if horizontal:
		for x in range(top.position.x, top.end.x):
			var c := Vector2i(x, pick)
			if shape.has(c):
				line_cells.append(c)
	else:
		for y in range(top.position.y, top.end.y):
			var c := Vector2i(pick, y)
			if shape.has(c):
				line_cells.append(c)
	if line_cells.size() <= target:
		return
	var remove := line_cells.size() - target
	var left := 0
	var right := line_cells.size() - 1
	while remove > 0 and left <= right:
		shape.erase(line_cells[left])
		left += 1
		remove -= 1
		if remove <= 0:
			break
		shape.erase(line_cells[right])
		right -= 1
		remove -= 1


## 左右相邻是否算连续高台：U、L/U 算有；L/S 或空算没有
func _side_has_ground(cell: Vector2i, shape: Dictionary, stair_cells: Dictionary) -> bool:
	if not shape.has(cell):
		return false
	if stair_cells.has(cell):
		return not _wall_stair_cells.has(cell)
	return true


## 高台顶部草组（右侧上半部分 4x4）：按四邻缺哪边选择图块
func _edge_atlas(has_n: bool, has_s: bool, has_w: bool, has_e: bool) -> Vector2i:
	var miss_n := not has_n
	var miss_s := not has_s
	var miss_w := not has_w
	var miss_e := not has_e

	# 右侧上半部分草组，坐标：1,1 在左上，(行,列) 共 4x4
	if miss_n and miss_s and miss_w and miss_e:
		return Vector2i(8, 3)    # 4,4
	if miss_n and miss_s and miss_w:
		return Vector2i(5, 3)    # 4,1
	if miss_n and miss_s and miss_e:
		return Vector2i(7, 3)    # 4,3
	if miss_n and miss_s:
		return Vector2i(6, 3)    # 4,2
	if miss_n and miss_w and miss_e:
		return Vector2i(8, 0)    # 1,4
	if miss_s and miss_w and miss_e:
		return Vector2i(8, 2)    # 3,4
	if miss_w and miss_e:
		return Vector2i(8, 1)    # 2,4
	if miss_n and miss_w:
		return Vector2i(5, 0)    # 1,1
	if miss_n and miss_e:
		return Vector2i(7, 0)    # 1,3
	if miss_s and miss_w:
		return Vector2i(5, 2)    # 3,1
	if miss_s and miss_e:
		return Vector2i(7, 2)    # 3,3
	if miss_n:
		return Vector2i(6, 0)    # 1,2
	if miss_s:
		return Vector2i(6, 2)    # 3,2
	if miss_w:
		return Vector2i(5, 1)    # 2,1
	if miss_e:
		return Vector2i(7, 1)    # 2,3
	return Vector2i(6, 1)        # 2,2


## 每个南边草地下面放一排岩壁
func _build_wall(shape: Dictionary) -> Dictionary:
	var column_h := {}
	for cell in shape:
		if shape.has(cell + Vector2i(0, 1)):
			continue
		var w: Vector2i = cell + Vector2i(0, 1)
		# 地图边缘行也要正常铺岩壁，和内部格子同一套逻辑
		if w.x < 0 or w.x >= map_width or w.y < 0 or w.y >= map_height:
			continue
		_cells[w.y][w.x] = Kind.WALL
		_rock_cells[w] = true
		column_h[w] = 1
	return column_h


func _paint_wall_art(column_h: Dictionary, shape: Dictionary, stair_cells: Dictionary) -> void:
	for w in column_h:
		if stair_cells.has(w):
			continue
		var g: Vector2i = w + Vector2i(0, -1)
		var has_w := _side_has_ground(g + Vector2i(-1, 0), shape, stair_cells)
		var has_e := _side_has_ground(g + Vector2i(1, 0), shape, stair_cells)
		var wall_w := has_w or _is_wall_cell(w + Vector2i(-1, 0))
		var wall_e := has_e or _is_wall_cell(w + Vector2i(1, 0))
		_wall_tiles[w] = _wall_art_by_sides(wall_w, wall_e)


func _wall_art_by_sides(has_w: bool, has_e: bool) -> Vector2i:
	if not has_w and not has_e:
		return WALL_TOP_SINGLE
	if not has_w:
		return WALL_TOP_LEFT
	if not has_e:
		return WALL_TOP_RIGHT
	return WALL_TOP_MID


## U 上方紧邻 G：W 填在 U 自己的底层；
## 隔一格才有 G：U 自己不填，W 填在 G 下面那一格
func _fill_u_bg(u_cell: Vector2i) -> void:
	var a1: Vector2i = u_cell + Vector2i(0, -1)
	var a2: Vector2i = u_cell + Vector2i(0, -2)
	if _is_plateau_ground(a1) and not _stair_cells.has(a1):
		_set_wall_bg(u_cell, a1)
	elif _is_plateau_ground(a2) and not _stair_cells.has(a2):
		_set_wall_bg(a1, a2)


## 用 G 左右的高台情况决定墙贴图类型
func _set_wall_bg(target: Vector2i, g_above: Vector2i) -> void:
	_stair_bg[target] = _wall_art_by_sides(
		_plateau_cells.has(g_above + Vector2i(-1, 0)),
		_plateau_cells.has(g_above + Vector2i(1, 0)))


func _place_stair_u(u_cell: Vector2i, top_art: Vector2i) -> void:
	_original_u_cells[u_cell] = true
	_wall_tiles[u_cell] = top_art
	_masked_stair_cells[u_cell] = true
	_stair_cells[u_cell] = true
	_stair_top_cells[u_cell] = true
	_fill_u_bg(u_cell)

	# 上下紧邻的 U：同一竖列只保留最上面的 U，其余降级为 L/U
	var above: Vector2i = u_cell + Vector2i(0, -1)
	var below: Vector2i = u_cell + Vector2i(0, 1)
	var d := below
	if _stair_top_cells.has(above):
		_demote_u_to_mid(u_cell)
		while _stair_top_cells.has(d):
			_demote_u_to_mid(d)
			d += Vector2i(0, 1)
	elif _stair_top_cells.has(below):
		while _stair_top_cells.has(d):
			_demote_u_to_mid(d)
			d += Vector2i(0, 1)


func _demote_u_to_mid(cell: Vector2i) -> void:
	if not _stair_top_cells.has(cell):
		return
	var art: Vector2i = _wall_tiles.get(cell, RAMP_LEFT_TOP)
	var mid_art := STAIR_MID_LEFT if art == RAMP_LEFT_TOP else STAIR_MID_RIGHT
	_wall_tiles[cell] = mid_art
	_stair_top_cells.erase(cell)
	_stair_bg[cell] = WALL_TOP_LEFT if mid_art == STAIR_MID_LEFT else WALL_TOP_RIGHT


## 楼梯位置由 U 决定；L/S 之后按下方地形和遮挡关系决定是否渲染
func _build_stairs(side: int, shape: Dictionary) -> Dictionary:
	var inward := 1 if side < 0 else -1
	var outward := -inward
	var wall_u: Array[Vector2i] = []
	var grass_u: Array[Vector2i] = []
	for cell in shape:
		if _stair_cells.has(cell):
			continue
		if not _is_plain_ground(Vector2i(cell.x + outward, cell.y)):
			continue
		if not _is_plateau_ground(Vector2i(cell.x + inward, cell.y)):
			continue
		var below: Vector2i = cell + Vector2i(0, 1)
		if _is_wall_cell(below):
			wall_u.append(cell)
		elif _is_plateau_ground(below):
			grass_u.append(cell)
	var by_row := func(a: Vector2i, b: Vector2i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x if side < 0 else a.x > b.x
	wall_u.sort_custom(by_row)
	grass_u.sort_custom(by_row)
	var ordered: Array[Vector2i] = []
	ordered.append_array(wall_u)
	ordered.append_array(grass_u)
	for u in ordered:
		var placed := _try_build_stairs(side, u)
		if not placed.is_empty():
			return placed
	return {}


func _try_build_stairs(side: int, u_cell: Vector2i) -> Dictionary:
	var x: int = u_cell.x
	var g: int = u_cell.y
	var top_art := RAMP_LEFT_TOP if side < 0 else RAMP_RIGHT_TOP
	var bottom_art := RAMP_LEFT_BOTTOM if side < 0 else RAMP_RIGHT_BOTTOM
	var lower_edge := WALL_TOP_LEFT if side < 0 else WALL_TOP_RIGHT
	var inward := 1 if side < 0 else -1
	var outward := -inward
	var grass_dir := Vector2i(inward, 0)

	var exit := Vector2i(x + inward, g)
	if not _is_plateau_ground(u_cell) or not _is_plateau_ground(exit):
		return {}
	if _stair_cells.has(u_cell) or _stair_cells.has(exit):
		return {}
	var grass_beside := 0
	for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
		var n: Vector2i = u_cell + d
		if _is_plateau_ground(n):
			grass_beside += 1
	if grass_beside == 0:
		return {}

	var below := Vector2i(x, g + 1)
	# U 正下方是 G：L/S 被草地遮挡不渲染，但楼梯本身仍然可以上下
	if _is_plateau_ground(below):
		if _stair_cells.has(below):
			return {}
		var entry := Vector2i(x + outward, g + 1)
		if not _is_plain_ground(entry):
			return {}
		_stair_grass_dir[u_cell] = grass_dir
		_place_stair_u(u_cell, top_art)
		_stair_open_edges[u_cell] = Vector2i(x + outward, g)
		_stair_open_edges[below] = entry
		# 只连相邻格：单位逐个格子走上去，避免长斜线穿过高台边缘碰撞
		if not _stair_cells.has(entry):
			_stair_diagonals.append([entry, below])
		return {u_cell: true}

	# 下方是墙且没有遮挡：必须渲染 L/S；L/S 下面不能再是墙
	if _is_wall_cell(below):
		if not _is_plain_ground(Vector2i(below.x, below.y + 1)):
			return {}
		var entry := Vector2i(x + outward, g + 1)
		_stair_grass_dir[u_cell] = grass_dir
		_stair_grass_dir[below] = grass_dir
		_place_stair_u(u_cell, top_art)
		_cells[below.y][below.x] = Kind.GROUND
		_wall_stair_cells[below] = true
		_wall_tiles[below] = bottom_art
		_masked_stair_cells[below] = true
		_stair_bg[below] = lower_edge
		_rock_cells.erase(below)
		_stair_cells[below] = true
		_stair_links[u_cell] = below
		_stair_links[below] = u_cell
		# 入口 -> 底部 L/S -> U 都是相邻格连接，不要一步跨多格
		_stair_diagonals.append([below, u_cell])
		if _is_plain_ground(entry) and not _stair_cells.has(entry):
			_stair_diagonals.append([entry, below])
		return {u_cell: true, below: true}

	return {}


## 沿高台左右边缘的竖直长楼梯：U + N 个 L/U，最下面的 L/S 落在墙行。
## 楼梯不能压在墙上，所以 L/S 下方必须是普通地面；若最后一段下面是地面，
## 则不画 L/S，只保留 U 和 L/U。
func _build_edge_stairs(side: int, shape: Dictionary) -> Dictionary:
	var outward := -1 if side < 0 else 1
	var inward := -outward
	var starts: Array[Vector2i] = []
	for cell in shape:
		if _stair_cells.has(cell):
			continue
		if _is_plain_ground(Vector2i(cell.x + outward, cell.y)) \
				and _is_plateau_ground(Vector2i(cell.x + inward, cell.y)):
			starts.append(cell)
	if starts.is_empty():
		return {}
	# 用 _rng 洗牌，同样的种子结果一致
	for i in range(starts.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := starts[i]
		starts[i] = starts[j]
		starts[j] = tmp

	for start in starts:
		# U 是锚点，L/U 顺着边缘一直铺到最下面的墙行
		var run: Array[Vector2i] = []
		var cur := start
		while true:
			if not shape.has(cur) or _stair_cells.has(cur):
				break
			if not _is_plain_ground(Vector2i(cur.x + outward, cur.y)):
				break
			if not _is_plateau_ground(Vector2i(cur.x + inward, cur.y)):
				break
			run.append(cur)
			var next: Vector2i = Vector2i(cur.x, cur.y + 1)
			if not _is_plateau_ground(next):
				break
			cur = next
		if run.is_empty():
			continue

		var last: Vector2i = run[run.size() - 1]
		var below: Vector2i = Vector2i(last.x, last.y + 1)
		var ls_cell := below
		var has_ls := false
		if _stair_cells.has(below):
			continue
		if _is_wall_cell(ls_cell):
			# 下方是墙且没有遮挡：必须渲染 L/S；L/S 下面不能再是墙
			if not _is_plain_ground(Vector2i(ls_cell.x, ls_cell.y + 1)):
				continue
			has_ls = true

		var exit := Vector2i(start.x + inward, start.y)
		if not _is_plateau_ground(exit) or _stair_cells.has(exit):
			continue
		var entry := Vector2i(ls_cell.x + outward, ls_cell.y)
		var can_walk := has_ls and _is_plain_ground(entry) \
			and not _stair_cells.has(entry)

		var top_art := RAMP_LEFT_TOP if side < 0 else RAMP_RIGHT_TOP
		var mid_art := STAIR_MID_LEFT if side < 0 else STAIR_MID_RIGHT
		var bottom_art := RAMP_LEFT_BOTTOM if side < 0 else RAMP_RIGHT_BOTTOM
		var rock := WALL_TOP_LEFT if side < 0 else WALL_TOP_RIGHT
		var grass_dir := Vector2i(inward, 0)
		var placed := {}
		for i in run.size():
			var c: Vector2i = run[i]
			if i == 0:
				_place_stair_u(c, top_art)
			else:
				_wall_tiles[c] = mid_art
				_masked_stair_cells[c] = true
				_stair_cells[c] = true
				_stair_bg[c] = rock
			_stair_grass_dir[c] = grass_dir
			_stair_open_edges[c] = Vector2i(c.x + outward, c.y)
			placed[c] = true
		if has_ls:
			_cells[ls_cell.y][ls_cell.x] = Kind.GROUND
			_wall_stair_cells[ls_cell] = true
			_wall_tiles[ls_cell] = bottom_art
			_masked_stair_cells[ls_cell] = true
			_stair_bg[ls_cell] = rock
			_rock_cells.erase(ls_cell)
			_stair_cells[ls_cell] = true
			_stair_grass_dir[ls_cell] = grass_dir
			if can_walk:
				_stair_links[last] = ls_cell
				_stair_links[ls_cell] = last
				_stair_open_edges[ls_cell] = Vector2i(ls_cell.x + outward, ls_cell.y)
				# 入口 -> 底部 L/S -> 最下一格高台，全部相邻连接
				_stair_diagonals.append([entry, ls_cell])
				_stair_diagonals.append([ls_cell, last])
			else:
				# L/S 侧入口不通时，至少保留从边缘侧面上去的通道
				var fallback_entry := Vector2i(last.x + outward, last.y)
				if _is_plain_ground(fallback_entry) \
						and not _stair_cells.has(fallback_entry):
					_stair_diagonals.append([fallback_entry, last])
			placed[ls_cell] = true
		else:
			# 没有 L/S（被遮挡或下面是地面）：从最下一格高台侧面进入
			var side_entry := Vector2i(last.x + outward, last.y)
			if _is_plain_ground(side_entry) and not _stair_cells.has(side_entry):
				_stair_diagonals.append([side_entry, last])
		return placed
	return {}


func _clear_castle_area(center: Vector2i) -> void:
	for y in range(center.y - castle_clear_radius, center.y + castle_clear_radius + 1):
		for x in range(center.x - castle_clear_radius, center.x + castle_clear_radius + 1):
			if not _inside_interior(x, y):
				continue
			var dx := x - center.x
			var dy := y - center.y
			if dx * dx + dy * dy <= castle_clear_radius * castle_clear_radius:
				_open_cell(Vector2i(x, y))

	for dy in range(0, 7):
		for dx in range(-2, 3):
			var x := center.x + dx
			var y := center.y + dy
			if _inside_interior(x, y):
				_open_cell(Vector2i(x, y))


func _open_cell(cell: Vector2i) -> void:
	_cells[cell.y][cell.x] = Kind.GROUND
	_wall_tiles.erase(cell)


# ---------- 连通性 ----------

func _connect_castles(left: Vector2i, right: Vector2i) -> void:
	var start := left + Vector2i(0, 2)
	var goal := right + Vector2i(0, 2)
	if _bfs_connected(start, goal):
		return

	var astar := AStar2D.new()
	var ids := {}
	for y in range(1, map_height - 1):
		for x in range(1, map_width - 1):
			var id := astar.get_available_point_id()
			var weight := 1.0 if _cells[y][x] == Kind.GROUND else 8.0
			astar.add_point(id, Vector2(x, y), weight)
			ids[Vector2i(x, y)] = id

	var offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cell in ids:
		for d in offsets:
			var neighbor: Vector2i = cell + d
			if ids.has(neighbor):
				astar.connect_points(ids[cell], ids[neighbor])

	var path := astar.get_id_path(ids[start], ids[goal])
	if path.is_empty():
		_carve_line(start, goal)
		return

	for id in path:
		var p := astar.get_point_position(id)
		_open_passage(Vector2i(roundi(p.x), roundi(p.y)))

	if not _bfs_connected(start, goal):
		_carve_line(start, goal)


func _open_passage(center: Vector2i) -> void:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var x := center.x + dx
			var y := center.y + dy
			if not _inside_interior(x, y):
				continue
			if _cells[y][x] != Kind.WALL:
				continue
			_cells[y][x] = Kind.GROUND
			_wall_tiles.erase(Vector2i(x, y))
			carved_passages += 1


func _carve_line(a: Vector2i, b: Vector2i) -> void:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in steps + 1:
		var t := float(i) / float(maxi(steps, 1))
		var p := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		_open_passage(p)


func _bfs_connected(start: Vector2i, goal: Vector2i) -> bool:
	if not _is_ground(start) or not _is_ground(goal):
		return false
	var queue: Array[Vector2i] = [start]
	var seen := {start: true}
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		if cell == goal:
			return true
		for d in dirs:
			var n: Vector2i = cell + d
			if _is_ground(n) and not _stone_cells.has(n) and not seen.has(n):
				seen[n] = true
				queue.append(n)
	return false


# ---------- 装饰：石头与树丛 ----------

func _stair_protected_cells() -> Dictionary:
	var out := {}
	for pair in _stair_diagonals:
		for c in pair:
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					out[c + Vector2i(dx, dy)] = true
	return out


func _in_zones(cell: Vector2i, zones: Array) -> bool:
	for z in zones:
		if z.has_point(cell):
			return true
	return false


func _can_place_rock_cluster(cell: Vector2i, zones: Array, protected: Dictionary) -> bool:
	if _stair_cells.has(cell) or protected.has(cell) or _in_zones(cell, zones):
		return false
	if _stone_cells.has(cell) or _mine_cells.has(cell):
		return false
	# 岸边一格留空，单位上岸/下水时不会被石头卡在岸边
	if _near_water(cell):
		return false
	return _is_plain_ground(cell) or _is_plateau_ground(cell)


func _near_water(cell: Vector2i) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if _water_cells.has(cell + Vector2i(dx, dy)):
				return true
	return false


func _find_rock_center(zones: Array, protected: Dictionary) -> Vector2i:
	for i in 120:
		var cell := Vector2i(
			_rng.randi_range(3, map_width - 4),
			_rng.randi_range(3, map_height - 4))
		if not _can_place_rock_cluster(cell, zones, protected):
			continue
		# 石堆之间拉开距离，整体更分散
		var far_enough := true
		for other in _stone_cells:
			if Vector2(cell.x - other.x, cell.y - other.y).length() < 5.0:
				far_enough = false
				break
		if far_enough:
			return cell
	return Vector2i(-1, -1)


func _place_stones(left: Vector2i, right: Vector2i) -> void:
	var zones := [_castle_zone(left), _castle_zone(right)]
	var protected := _stair_protected_cells()
	var target := _scaled_count(_rng.randi_range(18, 28))
	var neighbors := [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
	]
	var group_guard := 0
	while _stone_cells.size() < target and group_guard < _scaled_count(200):
		group_guard += 1
		var center := _find_rock_center(zones, protected)
		if center.x < 0:
			break
		var center_on_plateau := _is_plateau_ground(center)
		# 石堆大小：1 块 10%，2 块 50%，3 块 40%
		var group_size := 2
		var roll := _rng.randf()
		if roll < 0.10:
			group_size = 1
		elif roll >= 0.60:
			group_size = 3
		var group_cells: Array[Vector2i] = [center]
		var tries := 0
		while group_cells.size() < group_size and tries < 20:
			tries += 1
			var off: Vector2i = neighbors[_rng.randi_range(0, neighbors.size() - 1)]
			var neighbor_cell: Vector2i = center + off
			if group_cells.has(neighbor_cell) or _stone_cells.has(neighbor_cell):
				continue
			if not _can_place_rock_cluster(neighbor_cell, zones, protected):
				continue
			if center_on_plateau != _is_plateau_ground(neighbor_cell):
				continue
			group_cells.append(neighbor_cell)

		for i in group_cells.size():
			if _stone_cells.size() >= target:
				break
			var extra_cell: Vector2i = group_cells[i]
			var variant := 3
			var offset := Vector2.ZERO
			if i > 0:
				variant = 0 if _rng.randf() < 0.7 else 1
				var toward := Vector2(center.x - extra_cell.x, center.y - extra_cell.y).normalized()
				offset = toward * _rng.randf_range(18.0, 30.0)
			offset += Vector2(_rng.randf_range(-5.0, 5.0), _rng.randf_range(-5.0, 5.0))
			_rock_offsets[extra_cell] = offset
			_stone_cells[extra_cell] = variant

	# 石头群不能把两个城堡隔断
	var start := left + Vector2i(0, 2)
	var goal := right + Vector2i(0, 2)
	var guard := 0
	while not _route_connected(start, goal) and not _stone_cells.is_empty() and guard < 200:
		guard += 1
		var keys := _stone_cells.keys()
		var removed: Vector2i = keys[_rng.randi_range(0, keys.size() - 1)]
		_stone_cells.erase(removed)
		_rock_offsets.erase(removed)

	for cell in _stone_cells:
		_spawn_rock(cell, int(_stone_cells[cell]), _rock_offsets.get(cell, Vector2.ZERO))


func _spawn_rock(cell: Vector2i, variant: int, visual_offset: Vector2) -> void:
	var stone_scale := 1.0
	if variant == 0:
		stone_scale = 1.35
	elif variant == 1:
		stone_scale = 1.2
	elif variant == 2:
		stone_scale = 1.05
	var spr := Sprite2D.new()
	spr.texture = ROCK_TEXTURES[variant]
	spr.position = _cell_world(cell) + visual_offset
	spr.scale = Vector2(stone_scale, stone_scale)
	spr.flip_h = _rng.randf() < 0.5
	spr.z_index = 0
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.set_meta("map_decor", true)
	_decor_root.call_deferred("add_child", spr)


func _make_strip_frames(texture: Texture2D, frame_size: Vector2i, count: int, \
		fps: float) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.add_animation("anim")
	frames.set_animation_speed("anim", fps)
	frames.set_animation_loop("anim", true)
	for i in count:
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(i * frame_size.x, 0, frame_size.x, frame_size.y)
		frames.add_frame("anim", atlas)
	return frames


func _ensure_water_rock_frames() -> void:
	if not _water_rock_frames.is_empty():
		return
	for tex in WATER_ROCK_TEXTURES:
		_water_rock_frames.append(
			_make_strip_frames(tex, Vector2i(64, 64), 16, 9.0))


## 在河面横着摆一排石头，留 1~2 格缺口，形成“拦河石坝”
func _place_river_stone_bar() -> void:
	if _river_path_points.size() < 8:
		return
	if _rng.randf() >= RIVER_STONE_BAR_CHANCE:
		return
	var n := _river_path_points.size()
	var idx := _rng.randi_range(n / 4, (n * 3) / 4)
	var prev: Vector2i = _river_path_points[idx - 1]
	var next: Vector2i = _river_path_points[idx + 1] if idx + 1 < n \
		else _river_path_points[idx]
	var flow := Vector2(next - prev)
	if flow == Vector2.ZERO:
		return
	# 河岸沿水流方向延伸；拦河石沿河岸法线方向横跨河面
	var normal := Vector2(-flow.y, flow.x).normalized()
	var center: Vector2i = _river_path_points[idx]
	var half_a: Array[Vector2i] = []
	var half_b: Array[Vector2i] = []
	for side in 2:
		var direction := normal if side == 0 else -normal
		var offset := Vector2.ZERO
		for _step in RIVER_BAR_MAX_SPAN:
			offset += direction
			var cell := center + Vector2i(roundi(offset.x), roundi(offset.y))
			if not _water_cells.has(cell):
				break
			if cell == center or half_a.has(cell) or half_b.has(cell):
				continue
			if side == 0:
				half_a.append(cell)
			else:
				half_b.append(cell)
	var cells: Array[Vector2i] = []
	for i in range(half_a.size() - 1, -1, -1):
		cells.append(half_a[i])
	cells.append(center)
	cells.append_array(half_b)
	if cells.size() < 3:
		return
	# 先随机留 1–2 个缺口，再保证任何一段连续石带都不超过 RIVER_BAR_MAX_RUN 块
	var gap_count := 1 if _rng.randf() < RIVER_BAR_SINGLE_GAP_CHANCE else 2
	var gaps := {}
	var guard := 0
	while gaps.size() < gap_count and guard < 20:
		guard += 1
		gaps[_rng.randi_range(0, cells.size() - 1)] = true
	var run := 0
	for i in cells.size():
		if gaps.has(i):
			run = 0
			continue
		run += 1
		if run > RIVER_BAR_MAX_RUN:
			gaps[i] = true
			run = 0
	for i in cells.size():
		if gaps.has(i):
			continue
		var cell := cells[i]
		if _water_stone_cells.has(cell):
			continue
		var variant := _rng.randi_range(0, WATER_ROCK_TEXTURES.size() - 1)
		_water_stone_cells[cell] = variant
		_spawn_water_rock(cell, variant)


func _place_water_stones() -> void:
	if _water_cells.size() < 8:
		return
	_place_river_stone_bar()
	# 水中石头数量随水域面积增减
	var target := clampi(int(_water_cells.size() / WATER_STONE_AREA_PER_STONE),
		WATER_STONE_MIN, _scaled_count(WATER_STONE_MAX))
	var keys := _water_cells.keys()
	var placed := 0
	var tries := 0
	while placed < target and tries < 300:
		tries += 1
		var cell: Vector2i = keys[_rng.randi_range(0, keys.size() - 1)]
		if not _inside_interior(cell.x, cell.y):
			continue
		if _water_stone_cells.has(cell):
			continue
		# 水中石头只放在湖心，岸边一格保持清水，避免挡住上下岸
		var near_land := false
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				if not _water_cells.has(cell + Vector2i(dx, dy)):
					near_land = true
		if near_land:
			continue
		var near_stone := false
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				if _water_stone_cells.has(cell + Vector2i(dx, dy)):
					near_stone = true
		if near_stone:
			continue
		var variant := _rng.randi_range(0, WATER_ROCK_TEXTURES.size() - 1)
		_water_stone_cells[cell] = variant
		_spawn_water_rock(cell, variant)
		placed += 1


func _spawn_water_rock(cell: Vector2i, variant: int) -> void:
	_ensure_water_rock_frames()
	var spr := AnimatedSprite2D.new()
	spr.sprite_frames = _water_rock_frames[variant]
	spr.animation = "anim"
	spr.frame = _rng.randi_range(0, 15)
	spr.speed_scale = _rng.randf_range(0.85, 1.15)
	spr.flip_h = _rng.randf() < 0.5
	spr.position = _cell_world(cell)
	spr.z_index = 0
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.set_meta("map_decor", true)
	_decor_root.call_deferred("add_child", spr)
	spr.play()


# ---------- 金矿群 ----------

func _can_place_gold_mine(cell: Vector2i, zones: Array, protected: Dictionary) -> bool:
	if _stair_cells.has(cell) or protected.has(cell) or _in_zones(cell, zones):
		return false
	if _stone_cells.has(cell) or _mine_cells.has(cell):
		return false
	return _is_plain_ground(cell) or _is_plateau_ground(cell)


## 矿格周围一圈也必须同地形，避免矿块画到高台/平原交界上
func _gold_terrain_margin_ok(cell: Vector2i, on_plateau: bool) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var n := cell + Vector2i(dx, dy)
			if not _inside_interior(n.x, n.y):
				return false
			if on_plateau:
				if not _is_plateau_ground(n):
					return false
			else:
				if not _is_plain_ground(n):
					return false
	return true


## 金矿贴图比一格大，旁边紧贴石头时岩石碰撞会藏在矿堆下面，
## 看上去就像“金矿把兵挡住了”；周围一圈保持干净。
func _gold_obstacle_margin_ok(cell: Vector2i) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var n := cell + Vector2i(dx, dy)
			if _stone_cells.has(n) or _water_stone_cells.has(n):
				return false
	return true


func _gold_center_ok(cell: Vector2i, zones: Array, protected: Dictionary) -> bool:
	return _can_place_gold_mine(cell, zones, protected) \
		and _gold_terrain_margin_ok(cell, _is_plateau_ground(cell)) \
		and _gold_obstacle_margin_ok(cell)


## 除了地形合适，还要求和其他金矿拉开距离，避免矿堆连成一片
func _gold_spacing_ok(cell: Vector2i) -> bool:
	for other in _mine_cells:
		if maxi(absi(cell.x - other.x), absi(cell.y - other.y)) < GOLD_MIN_SPACING:
			return false
	return true


func _gold_spot_ok(cell: Vector2i, zones: Array, protected: Dictionary) -> bool:
	return _gold_center_ok(cell, zones, protected) and _gold_spacing_ok(cell)


func _find_gold_center(zones: Array, protected: Dictionary, x_min: int, x_max: int) -> Vector2i:
	for i in 120:
		var cell := Vector2i(
			_rng.randi_range(x_min, x_max),
			_rng.randi_range(3, map_height - 4))
		if _gold_spot_ok(cell, zones, protected):
			return cell
	return Vector2i(-1, -1)


func _add_gold_pile_center(cell: Vector2i, pile_centers: Array[Vector2i]) -> void:
	_mine_cells[cell] = 4
	_mine_offsets[cell] = Vector2(_rng.randf_range(-4.0, 4.0), \
		_rng.randf_range(-4.0, 4.0))
	_mine_outward[cell] = Vector2.DOWN
	pile_centers.append(cell)


func _sort_cells_by_y(a: Vector2i, b: Vector2i) -> bool:
	if a.y == b.y:
		return a.x < b.x
	return a.y < b.y


func _place_gold_mines(left: Vector2i, right: Vector2i) -> void:
	var zones := [_castle_zone(left), _castle_zone(right)]
	var protected := _stair_protected_cells()
	var total := _scaled_count(gold_cluster_count)
	var pair_count := maxi(1, total / 2)
	var mid_x := int(map_width / 2)
	var max_offset := maxi(8, roundi(24.0 * _linear_scale))
	var pile_centers: Array[Vector2i] = []
	# 每侧半场纵向分成若干带，一对矿各占一条带，保证从北到南铺开而不是挤在城堡附近
	var band_height := maxf(2.0, float(map_height - 12) / float(pair_count))
	for pair_index in pair_count:
		var y_min := 6 + int(round(band_height * pair_index))
		var y_max := mini(6 + int(round(band_height * (pair_index + 1))) - 1, map_height - 7)
		var placed_pair := false
		for _attempt in 60:
			var left_cell := Vector2i(left.x + _rng.randi_range(7, max_offset),
				_rng.randi_range(y_min, maxi(y_min, y_max)))
			var right_cell := Vector2i(right.x - _rng.randi_range(7, max_offset),
				_rng.randi_range(y_min, maxi(y_min, y_max)))
			# 矿必须留在各自半场，别越过中线
			if left_cell.x >= mid_x - 1 or right_cell.x <= mid_x:
				continue
			if not _gold_spot_ok(left_cell, zones, protected):
				continue
			if not _gold_spot_ok(right_cell, zones, protected):
				continue
			_add_gold_pile_center(left_cell, pile_centers)
			_add_gold_pile_center(right_cell, pile_centers)
			placed_pair = true
			break
		if not placed_pair:
			# 地形实在放不下时，仍在左右半图各补一个
			var fallback_left := _find_gold_center(zones, protected, 3, mid_x - 2)
			var fallback_right := _find_gold_center(zones, protected, mid_x + 1, map_width - 4)
			if fallback_left.x >= 0:
				_add_gold_pile_center(fallback_left, pile_centers)
			if fallback_right.x >= 0:
				_add_gold_pile_center(fallback_right, pile_centers)

	# 奇数总数时多出一座放在玩家半场，让玩家略微占优
	if total % 2 == 1:
		var bonus := _find_gold_center(zones, protected, 3, mid_x - 2)
		if bonus.x >= 0:
			_add_gold_pile_center(bonus, pile_centers)

	# 玩家走不到的金矿（没楼梯的高台、被高台围死的地块）直接去掉
	var start := left + Vector2i(0, 2)
	var goal := right + Vector2i(0, 2)
	_prune_unreachable_mines(start)
	var missing := total - _mine_cells.size()
	if missing > 0:
		_top_up_reachable_mines(start, zones, protected, pile_centers, missing)

	# 金矿不能彻底切断两座城堡之间的地面通路
	var guard := 0
	while not _route_connected(start, goal) and not _mine_cells.is_empty() and guard < 200:
		guard += 1
		var keys := _mine_cells.keys()
		var removed: Vector2i = keys[_rng.randi_range(0, keys.size() - 1)]
		_mine_cells.erase(removed)
		_mine_offsets.erase(removed)
		_mine_outward.erase(removed)

	var spawn_cells := _mine_cells.keys()
	spawn_cells.sort_custom(_sort_cells_by_y)
	for cell in spawn_cells:
		_spawn_gold_mine(cell, int(_mine_cells[cell]), _mine_offsets.get(cell, Vector2.ZERO), \
			_mine_outward.get(cell, Vector2.DOWN))
	for center_cell in pile_centers:
		if _mine_cells.has(center_cell):
			_spawn_gold_decor(center_cell)


func _spawn_gold_mine(cell: Vector2i, variant: int, visual_offset: Vector2, outward: Vector2) -> void:
	# 边缘小金块放大一些并向矿群中心偏移，贴在大矿之间
	var stone_scale := 1.0
	if variant <= 1:
		stone_scale = 1.4
	elif variant <= 3:
		stone_scale = 1.1
	var spr := Sprite2D.new()
	spr.texture = GOLD_STONE_TEXTURES[variant]
	spr.position = _cell_world(cell) + visual_offset
	spr.scale = Vector2(stone_scale, stone_scale)
	spr.z_index = 0
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.add_to_group("gold_mines")
	spr.set_meta("map_gold_mine", true)
	spr.set_meta("map_decor", true)
	spr.set_meta("cell", cell)
	spr.set_meta("outward", outward)
	_decor_root.call_deferred("add_child", spr)


## 同一格下半部叠几块小碎金，靠 Y 排序遮住大矿的下半部分
func _spawn_gold_decor(center: Vector2i) -> void:
	var base := _cell_world(center)
	var offsets := [
		Vector2(-20.0, 18.0),
		Vector2(20.0, 18.0),
		Vector2(0.0, 26.0),
		Vector2(-9.0, 28.0),
		Vector2(11.0, 28.0),
	]
	for i in offsets.size():
		if i >= 3 and _rng.randf() < 0.35:
			continue
		var off: Vector2 = offsets[i] + Vector2(
			_rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0))
		var variant := 0 if _rng.randf() < 0.65 else 1
		var spr := Sprite2D.new()
		spr.texture = GOLD_STONE_TEXTURES[variant]
		spr.position = base + off
		var stone_scale := _rng.randf_range(1.0, 1.15)
		spr.scale = Vector2(stone_scale, stone_scale)
		spr.flip_h = _rng.randf() < 0.5
		spr.z_index = 0
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.set_meta("map_decor", true)
		_decor_root.call_deferred("add_child", spr)


## 带障碍的连通性检查，防止成片金矿把城堡路线堵死
func _route_connected(start: Vector2i, goal: Vector2i, extra_blocked := {}) -> bool:
	if not _is_ground(start) or not _is_ground(goal):
		return false
	var queue: Array[Vector2i] = [start]
	var seen := {start: true}
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		if cell == goal:
			return true
		for d in dirs:
			var n: Vector2i = cell + d
			if _is_ground(n) and not _stone_cells.has(n) \
					and not _water_stone_cells.has(n) and not extra_blocked.has(n) \
					and not seen.has(n):
				seen[n] = true
				queue.append(n)
	return false


## 按寻路同样的规则（平地/水面可走、楼梯斜线连接高台）从起点算可达格
func _reachable_from(start: Vector2i) -> Dictionary:
	var reach := {}
	if not _can_stand(start):
		return reach
	var stair_links := {}
	for pair in _stair_diagonals:
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		if not stair_links.has(a):
			stair_links[a] = []
		stair_links[a].append(b)
		if not stair_links.has(b):
			stair_links[b] = []
		stair_links[b].append(a)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var queue: Array[Vector2i] = [start]
	reach[start] = true
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		for d in dirs:
			var n: Vector2i = cell + d
			if reach.has(n) or not _can_stand(n):
				continue
			if _plateau_cells.has(cell) != _plateau_cells.has(n):
				continue
			reach[n] = true
			queue.append(n)
		for n in stair_links.get(cell, []):
			if not reach.has(n) and _can_stand(n):
				reach[n] = true
				queue.append(n)
	return reach


func _can_stand(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.x >= map_width or cell.y < 0 or cell.y >= map_height:
		return false
	# 高台顶面有些格子把 _cells 记成 WALL 当岩壁立面，但实际可以站
	if _is_wall_cell(cell):
		return false
	if _stone_cells.has(cell) or _water_stone_cells.has(cell):
		return false
	return true


## 金矿格本身是障碍，只要旁边有可达的站立格，矿工就能挖
func _prune_unreachable_mines(start: Vector2i) -> void:
	var reach := _reachable_from(start)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	var unreachable: Array[Vector2i] = []
	for cell in _mine_cells:
		var ok := false
		for d in dirs:
			if reach.has(cell + d):
				ok = true
				break
		if not ok:
			unreachable.append(cell)
	for cell in unreachable:
		_mine_cells.erase(cell)
		_mine_offsets.erase(cell)
		_mine_outward.erase(cell)
	if not unreachable.is_empty():
		print("MapGenerator: 移除不可达金矿 ", unreachable.size(), " 个")


## 被剔除的金矿在可达区域重新补位，保持金矿总数
func _top_up_reachable_mines(start: Vector2i, zones: Array, protected: Dictionary,
		pile_centers: Array[Vector2i], missing: int) -> void:
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	var added := 0
	for _attempt in 300:
		if added >= missing:
			break
		var cell := Vector2i(_rng.randi_range(3, map_width - 4),
			_rng.randi_range(3, map_height - 4))
		if not _gold_spot_ok(cell, zones, protected):
			continue
		var reach := _reachable_from(start)
		var ok := false
		for d in dirs:
			if reach.has(cell + d):
				ok = true
				break
		if not ok:
			continue
		_add_gold_pile_center(cell, pile_centers)
		added += 1
	if added > 0:
		print("MapGenerator: 补位可达金矿 ", added, " 个")


func _can_place_bush(x: int, y: int, zones: Array, protected: Dictionary) -> bool:
	for dx in 2:
		for dy in 2:
			var cell := Vector2i(x + dx, y + dy)
			if not _is_plain_ground(cell) or _stair_cells.has(cell):
				return false
			if _stone_cells.has(cell) or _mine_cells.has(cell) or protected.has(cell):
				return false
			if _in_zones(cell, zones):
				return false
	return true


func _find_bush_center(zones: Array, protected: Dictionary) -> Vector2i:
	for i in 80:
		var x := _rng.randi_range(3, map_width - 5)
		var y := _rng.randi_range(3, map_height - 5)
		if _can_place_bush(x, y, zones, protected):
			return Vector2i(x, y)
	return Vector2i(-1, -1)


func _place_bushes(left: Vector2i, right: Vector2i) -> void:
	var zones := [_castle_zone(left), _castle_zone(right)]
	var protected := _stair_protected_cells()
	# 草的生成量翻倍
	var patch_count := _scaled_count(_rng.randi_range(4, 6) * 2)
	for _p in patch_count:
		var center := _find_bush_center(zones, protected)
		if center.x < 0:
			continue
		var rx := _rng.randf_range(2.0, 3.4)
		var ry := _rng.randf_range(1.7, 2.9)
		var theta := _rng.randf_range(0.0, TAU)
		_add_bush_patch(center, rx, ry, theta, _rng.randf() < 0.5, zones, protected)

	# 1~2 条穿过相邻高台之间的弯曲草带，像河流一样隔开区域
	var belts := _scaled_count(_rng.randi_range(1, 2))
	for _b in belts:
		var belt := _find_bush_belt()
		if belt.is_empty():
			continue
		var belt_center: Vector2i = belt["center"]
		var belt_rx: float = belt["rx"]
		var belt_ry: float = belt["ry"]
		var belt_theta: float = belt["theta"]
		# 长草带用两排多团重叠，整体更茂盛（一般 75~200 个草格）
		var dir := Vector2.from_angle(belt_theta)
		var perp := Vector2(-dir.y, dir.x)
		var family_a := _rng.randf() < 0.5
		for row in [-0.45, 0.45]:
			var row_f: float = row
			for k in 5:
				var t := (float(k) - 2.0) * 0.4
				var jitter := perp * (_rng.randf_range(-0.2, 0.2) + row_f) * belt_ry
				var off := dir * (belt_rx * t) + jitter
				var sub_center := Vector2i(roundi(belt_center.x + off.x),
					roundi(belt_center.y + off.y))
				_add_bush_patch(sub_center, belt_rx * 0.7, belt_ry, belt_theta,
					family_a, zones, protected)


## 在两个相邻高台之间找一条长条形草带的位置与朝向
func _find_bush_belt() -> Dictionary:
	var pairs: Array = []
	for i in _plateaus.size():
		for j in range(i + 1, _plateaus.size()):
			var a: Vector2 = _plateaus[i].get_center()
			var b: Vector2 = _plateaus[j].get_center()
			var d := a.distance_to(b)
			if d >= 5.0 and d <= 30.0:
				pairs.append([a, b, d])
	if pairs.is_empty():
		return {}
	var pick: Array = pairs[_rng.randi_range(0, pairs.size() - 1)]
	var a: Vector2 = pick[0]
	var b: Vector2 = pick[1]
	var d: float = pick[2]
	var center_v := (a + b) * 0.5
	return {
		"center": Vector2i(roundi(center_v.x), roundi(center_v.y)),
		"rx": clampf(d * 0.3, 2.2, 6.5),
		"ry": _rng.randf_range(1.3, 2.3),
		"theta": (b - a).angle(),
	}


## 一片有机形状的草群：椭圆 + 中轴弯曲 + 边缘起伏
func _add_bush_patch(center: Vector2i, rx: float, ry: float, theta: float, \
		family_a: bool, zones: Array, protected: Dictionary) -> void:
	var center_tex := 0 if family_a else 2
	var edge_tex := 1 if family_a else 3
	var cos_t := cos(theta)
	var sin_t := sin(theta)
	var phase1 := _rng.randf_range(0.0, TAU)
	var phase2 := _rng.randf_range(0.0, TAU)
	var bound := int(ceil(maxf(rx, ry) * 1.25))
	for dx in range(-bound, bound + 1):
		for dy in range(-bound, bound + 1):
			var lx := float(dx) * cos_t + float(dy) * sin_t
			var ly := -float(dx) * sin_t + float(dy) * cos_t
			# 让草带中心线弯起来，形成河流感
			ly -= sin(lx / maxf(rx, 0.1) * PI * 1.6 + phase1) * ry * 0.3
			var norm := (lx / rx) * (lx / rx) + (ly / ry) * (ly / ry)
			var ang := atan2(ly / ry, lx / rx)
			var wobble := 1.0 + 0.16 * sin(ang * 3.0 + phase2) \
				+ 0.08 * sin(ang * 7.0 + phase1)
			if norm > wobble:
				continue
			# 边缘局部稀疏，避免轮廓太光滑
			if norm > wobble * 0.82 and _rng.randf() < 0.25:
				continue
			var ax := center.x + dx
			var ay := center.y + dy
			var anchor := Vector2i(ax, ay)
			if _bush_cells.has(anchor):
				continue
			if not _can_place_bush(ax, ay, zones, protected):
				continue
			_bush_cells[anchor] = true
			var tex := center_tex if norm <= 0.58 else edge_tex
			# 边缘小草丛向草群中心挪半格左右，贴在大草丛之间
			var shift := Vector2.ZERO
			if norm > 0.55:
				var toward := Vector2(center.x - ax, center.y - ay)
				if toward.length() > 0.1:
					shift = toward.normalized() * _rng.randf_range(18.0, 32.0)
			shift += Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0))
			_spawn_bush(ax, ay, tex, shift)


func _spawn_bush(x: int, y: int, texture_index: int, visual_shift: Vector2) -> void:
	if _bush_frames.is_empty():
		for tex in BUSH_TEXTURES:
			_bush_frames.append(_make_strip_frames(
				tex, Vector2i(BUSH_FRAME_SIZE, BUSH_FRAME_SIZE), BUSH_FRAME_COUNT, 3.0))
	var block_center := Vector2(float(x + 1) * 64.0, float(y + 1) * 64.0) + visual_shift
	var spr := AnimatedSprite2D.new()
	spr.sprite_frames = _bush_frames[texture_index]
	spr.animation = "anim"
	spr.frame = _rng.randi_range(0, BUSH_FRAME_COUNT - 1)
	spr.speed_scale = _rng.randf_range(0.8, 1.2)
	# Y 排序基准放在草块中心：单位越过中心（走进上半格）后才会被草挡住
	spr.position = block_center
	spr.flip_h = _rng.randf() < 0.5
	spr.z_index = 0
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.add_to_group("bush")
	spr.set_meta("map_bush", true)
	spr.set_meta("hide_radius", 84.0)
	spr.set_meta("bush_center_offset", Vector2.ZERO)
	spr.scale = Vector2(BUSH_SCALE, BUSH_SCALE)
	# 直接挂在地图根节点下，和单位一起按脚的位置 Y 排序
	get_parent().call_deferred("add_child", spr)
	spr.play()


func _is_ground(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < map_width and cell.y >= 0 and cell.y < map_height \
		and int(_cells[cell.y][cell.x]) == Kind.GROUND


func _inside_interior(x: int, y: int) -> bool:
	return x >= 1 and x < map_width - 1 and y >= 1 and y < map_height - 1


func _is_plateau_ground(cell: Vector2i) -> bool:
	return _inside_interior(cell.x, cell.y) and _plateau_cells.has(cell)


func _is_plain_ground(cell: Vector2i) -> bool:
	return _inside_interior(cell.x, cell.y) and not _plateau_cells.has(cell) \
		and not _water_cells.has(cell) and int(_cells[cell.y][cell.x]) == Kind.GROUND


# ---------- 水域 ----------

func _is_dry_grass(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.x >= map_width or cell.y < 0 or cell.y >= map_height:
		return false
	if int(_cells[cell.y][cell.x]) != Kind.GROUND:
		return false
	if _plateau_cells.has(cell) or _stair_cells.has(cell) or _water_cells.has(cell):
		return false
	return true


func _water_can_be(cell: Vector2i, zones: Array, protected: Dictionary, \
		allow_border := false) -> bool:
	if not _is_dry_grass(cell):
		return false
	if not allow_border and not _inside_interior(cell.x, cell.y):
		return false
	if _castle_water_cells.has(cell):
		return false
	if protected.has(cell) or _in_zones(cell, zones):
		return false
	return true


## 城堡附近完全不进水，但把圆形边界做成轻微起伏，避免像硬切出来的圆
func _build_castle_water_block(centers: Array) -> void:
	_castle_water_cells.clear()
	for center_raw in centers:
		var center: Vector2i = center_raw
		var phase := _rng.randf_range(0.0, TAU)
		for dy in range(-10, 11):
			for dx in range(-10, 11):
				var cell := center + Vector2i(dx, dy)
				if cell.x < 0 or cell.x >= map_width or cell.y < 0 or cell.y >= map_height:
					continue
				var dist := sqrt(float(dx * dx + dy * dy))
				var angle := atan2(float(dy), float(dx))
				var wobble := 0.75 * sin(angle * 3.0 + phase) \
					+ 0.50 * sin(angle * 7.0 + phase * 1.7) \
					+ 0.30 * sin(angle * 11.0 + phase * 0.6)
				var limit := CASTLE_WATER_RADIUS + 1.2 + wobble
				if dist <= CASTLE_WATER_RADIUS or dist <= limit:
					_castle_water_cells[cell] = true


func _place_water(left: Vector2i, right: Vector2i) -> void:
	var zones: Array = []
	_build_castle_water_block([left, right])
	var protected := _stair_protected_cells()
	# 湖数量适度增加、单体保持小而分散
	var lake_count := maxi(1, roundi(_rng.randi_range(1, 3) * _linear_scale))
	for i in lake_count:
		_grow_lake(zones, protected)
	# 全图只保留一条河，不再有河流交叉
	var rivers_made := 0
	_river_avoid_water = true
	_target_river_area = int(round(TARGET_RIVER_AREA * _area_scale))
	var before := _water_cells.size()
	_place_river(zones, protected)
	# 避让模式更难找到路径；失败时再试一次，尽量保证有一条河
	if _water_cells.size() == before:
		_place_river(zones, protected)
	if _water_cells.size() > before:
		rivers_made += 1
	_river_avoid_water = false
	print("MapGenerator: water=", _water_cells.size(), " lakes=", _lake_groups.size(),
		" rivers=", rivers_made, " river=", _river_area, " path=", _river_path_len,
		" cl=", _river_clearance, " raw=", _river_fill_area)


## 随机向四周长出不规则湖面，面积 60~180 格
func _grow_lake(zones: Array, protected: Dictionary) -> void:
	for attempt in 80:
		var seed := Vector2i(
			_rng.randi_range(3, map_width - 4),
			_rng.randi_range(3, map_height - 4))
		if not _water_can_be(seed, zones, protected, true):
			continue
		# 湖泊数量随地图边长增加，单个湖泊保持小而分散
		var target := _rng.randi_range(60, 180)
		var cells := {seed: true}
		var frontier: Array[Vector2i] = []
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			frontier.append(seed + d)
		var guard := 0
		while cells.size() < target and not frontier.is_empty() and guard < target * 50:
			guard += 1
			var idx := _rng.randi_range(0, frontier.size() - 1)
			var cell: Vector2i = frontier[idx]
			frontier.remove_at(idx)
			if cells.has(cell):
				continue
			if not _water_can_be(cell, zones, protected, true):
				continue
			cells[cell] = true
			for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = cell + step
				if not cells.has(n):
					frontier.append(n)
		if cells.size() >= mini(100, target):
			var group_cells: Array[Vector2i] = []
			for c in cells:
				_water_cells[c] = true
				group_cells.append(c)
			_lake_groups.append(group_cells)
			return


func _river_cell_ok(cell: Vector2i, clearance: int, zones: Array, \
		protected: Dictionary, allow_water: bool, axis_vertical := -1) -> bool:
	if axis_vertical == 1:
		if cell.x < clearance or cell.x > map_width - 1 - clearance:
			return false
	elif axis_vertical == 0:
		if cell.y < clearance or cell.y > map_height - 1 - clearance:
			return false
	if not _is_dry_grass(cell) and not (allow_water and _water_cells.has(cell)):
		return false
	if _castle_water_cells.has(cell):
		return false
	if protected.has(cell) or _in_zones(cell, zones):
		return false
	for dx in range(-clearance, clearance + 1):
		for dy in range(-clearance, clearance + 1):
			var n := cell + Vector2i(dx, dy)
			if n.x < 0 or n.x >= map_width or n.y < 0 or n.y >= map_height:
				continue
			if _castle_water_cells.has(n):
				return false
			if protected.has(n) or _in_zones(n, zones):
				return false
			if _is_dry_grass(n):
				continue
			if allow_water and _water_cells.has(n):
				continue
			return false
	return true


func _bfs_river_path(sources: Array[Vector2i], goals: Dictionary, clearance: int, \
		zones: Array, protected: Dictionary, allow_water: bool, axis_vertical := -1) -> Array[Vector2i]:
	var queue: Array[Vector2i] = []
	var seen := {}
	var parent := {}
	for s in sources:
		if seen.has(s):
			continue
		if not _river_cell_ok(s, clearance, zones, protected, allow_water, axis_vertical):
			continue
		seen[s] = true
		parent[s] = Vector2i(-1, -1)
		queue.append(s)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var found := Vector2i(-1, -1)
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		if goals.has(cell):
			found = cell
			break
		for d in dirs:
			var n: Vector2i = cell + d
			if n.x < 0 or n.x >= map_width or n.y < 0 or n.y >= map_height:
				continue
			if seen.has(n):
				continue
			if not _river_cell_ok(n, clearance, zones, protected, allow_water, axis_vertical):
				continue
			seen[n] = true
			parent[n] = cell
			queue.append(n)
	if found.x < 0:
		return []
	var path: Array[Vector2i] = []
	var cur: Vector2i = found
	while cur.x >= 0 and cur.y >= 0:
		path.append(cur)
		var prev: Vector2i = parent.get(cur, Vector2i(-1, -1))
		cur = prev
	path.reverse()
	return path


func _find_edge_river_path(vertical: bool, clearance: int, zones: Array, \
		protected: Dictionary, allow_water := false) -> Array[Vector2i]:
	var sources: Array[Vector2i] = []
	var goals := {}
	var axis := 1 if vertical else 0
	if vertical:
		for x in map_width:
			var src_v := Vector2i(x, 0)
			if _river_cell_ok(src_v, clearance, zones, protected, allow_water, axis):
				sources.append(src_v)
			var goal_v := Vector2i(x, map_height - 1)
			if _river_cell_ok(goal_v, clearance, zones, protected, allow_water, axis):
				goals[goal_v] = true
	else:
		for y in map_height:
			var src_h := Vector2i(0, y)
			if _river_cell_ok(src_h, clearance, zones, protected, allow_water, axis):
				sources.append(src_h)
			var goal_h := Vector2i(map_width - 1, y)
			if _river_cell_ok(goal_h, clearance, zones, protected, allow_water, axis):
				goals[goal_h] = true
	if sources.is_empty() or goals.is_empty():
		return []
	return _bfs_river_path(sources, goals, clearance, zones, protected, allow_water, axis)


## 从指定湖泊的一侧连到离湖最远的地图边缘
func _find_lake_river_path(lake_cells: Array, clearance: int, zones: Array, \
		protected: Dictionary) -> Array[Vector2i]:
	var center := Vector2.ZERO
	for c in lake_cells:
		center += Vector2(c)
	center /= float(maxi(lake_cells.size(), 1))
	var left_dist := center.x
	var right_dist := float(map_width - 1) - center.x
	var top_dist := center.y
	var bottom_dist := float(map_height - 1) - center.y
	var farthest := 0
	var farthest_dist := left_dist
	if right_dist > farthest_dist:
		farthest = 1
		farthest_dist = right_dist
	if top_dist > farthest_dist:
		farthest = 2
		farthest_dist = top_dist
	if bottom_dist > farthest_dist:
		farthest = 3

	var axis := 0 if farthest <= 1 else 1
	var goals := {}
	var edge_goal := Vector2i.ZERO
	if farthest == 0:
		for y in map_height:
			edge_goal = Vector2i(0, y)
			if _river_cell_ok(edge_goal, clearance, zones, protected, false, axis):
				goals[edge_goal] = true
	elif farthest == 1:
		for y in map_height:
			edge_goal = Vector2i(map_width - 1, y)
			if _river_cell_ok(edge_goal, clearance, zones, protected, false, axis):
				goals[edge_goal] = true
	elif farthest == 2:
		for x in map_width:
			edge_goal = Vector2i(x, 0)
			if _river_cell_ok(edge_goal, clearance, zones, protected, false, axis):
				goals[edge_goal] = true
	else:
		for x in map_width:
			edge_goal = Vector2i(x, map_height - 1)
			if _river_cell_ok(edge_goal, clearance, zones, protected, false, axis):
				goals[edge_goal] = true
	if goals.is_empty():
		return []

	var sources: Array[Vector2i] = []
	var seen_sources := {}
	for c in lake_cells:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not _inside_interior(n.x, n.y) or seen_sources.has(n):
				continue
			if _water_cells.has(n):
				continue
			if _river_cell_ok(n, clearance, zones, protected, true, axis):
				seen_sources[n] = true
				sources.append(n)
	if sources.is_empty():
		return []
	return _bfs_river_path(sources, goals, clearance, zones, protected, true, axis)


## 河水填充格：避让模式下不能与已有水域相邻，保证多条河互不相交
func _river_fill_ok(cell: Vector2i, zones: Array, protected: Dictionary) -> bool:
	if not _water_can_be(cell, zones, protected, true):
		return false
	if _river_avoid_water:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				if _water_cells.has(cell + Vector2i(dx, dy)):
					return false
	return true


func _river_fill_cells(path: Array, clearance: int, zones: Array,
		protected: Dictionary) -> Dictionary:
	var fills := {}
	var radius_sq := clearance * clearance
	for cell_raw in path:
		var cell: Vector2i = cell_raw
		for dx in range(-clearance, clearance + 1):
			for dy in range(-clearance, clearance + 1):
				if dx * dx + dy * dy > radius_sq:
					continue
				var n := cell + Vector2i(dx, dy)
				if n.x < 0 or n.x >= map_width or n.y < 0 or n.y >= map_height:
					continue
				if _water_cells.has(n):
					continue
				if _river_fill_ok(n, zones, protected):
					fills[n] = true
	return fills


func _commit_river(fills: Dictionary) -> void:
	for c in fills:
		_water_cells[c] = true
	_river_area = fills.size()


func _river_edge_cells(vertical: bool, at_end: bool, clearance: int, zones: Array,
		protected: Dictionary, axis: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if vertical:
		var edge_y := map_height - 1 if at_end else 0
		for scan_x in map_width:
			var c := Vector2i(scan_x, edge_y)
			if _river_cell_ok(c, clearance, zones, protected, false, axis):
				out.append(c)
	else:
		var edge_x := map_width - 1 if at_end else 0
		for scan_y in map_height:
			var c := Vector2i(edge_x, scan_y)
			if _river_cell_ok(c, clearance, zones, protected, false, axis):
				out.append(c)
	return out


func _lake_river_sources(lake_cells: Array, clearance: int, zones: Array,
		protected: Dictionary, allow_water: bool, axis: int) -> Array[Vector2i]:
	var sources: Array[Vector2i] = []
	var seen := {}
	for c in lake_cells:
		var lc: Vector2i = c
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = lc + d
			if not _inside_interior(n.x, n.y) or seen.has(n):
				continue
			if _water_cells.has(n):
				continue
			if _river_cell_ok(n, clearance, zones, protected, allow_water, axis):
				seen[n] = true
				sources.append(n)
	return sources


func _farthest_lake_edge(lake_cells: Array) -> Dictionary:
	var center := Vector2.ZERO
	for c in lake_cells:
		center += Vector2(c)
	center /= float(maxi(lake_cells.size(), 1))
	var dists := [
		center.x,
		float(map_width - 1) - center.x,
		center.y,
		float(map_height - 1) - center.y,
	]
	var best := 0
	for i in range(1, 4):
		if float(dists[i]) > float(dists[best]):
			best = i
	return {"edge": best, "center": center}


func _resolve_river_waypoint(desired: Vector2i, clearance: int, zones: Array,
		protected: Dictionary, allow_water: bool, axis: int,
		radius: int) -> Vector2i:
	if _river_cell_ok(desired, clearance, zones, protected, allow_water, axis):
		return desired
	for r in range(1, radius + 1):
		var best := Vector2i(-1, -1)
		var best_dist := 1 << 30
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := desired + Vector2i(dx, dy)
				if c.x < 0 or c.x >= map_width or c.y < 0 or c.y >= map_height:
					continue
				if not _river_cell_ok(c, clearance, zones, protected, allow_water, axis):
					continue
				var d := dx * dx + dy * dy
				if d < best_dist:
					best_dist = d
					best = c
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


func _winding_waypoints(vertical: bool, primary_start: int, primary_end: int,
		cross_center: float, cross_len: int, clearance: int, zones: Array,
		protected: Dictionary, allow_water: bool) -> Array[Vector2i]:
	var waypoints: Array[Vector2i] = []
	var count := _rng.randi_range(5, 7)
	var amplitude := float(cross_len) * _rng.randf_range(0.30, 0.38)
	var lo := clearance + 1
	var hi := cross_len - 2 - clearance
	if hi < lo:
		return waypoints
	var axis := 1 if vertical else 0
	for i in count:
		var t := float(i + 1) / float(count + 1)
		var primary := int(round(lerpf(float(primary_start), float(primary_end), t)))
		var side := 1.0 if (i % 2) == 0 else -1.0
		var cross := int(round(cross_center + side * amplitude * _rng.randf_range(0.65, 1.0)))
		cross = clampi(cross, lo, hi)
		var desired := Vector2i(cross, primary) if vertical else Vector2i(primary, cross)
		var wp := _resolve_river_waypoint(desired, clearance, zones, protected,
			allow_water, axis, 7)
		if wp.x >= 0:
			waypoints.append(wp)
	return waypoints


func _build_river_via_waypoints(sources: Array[Vector2i], goals: Array[Vector2i],
		waypoints: Array[Vector2i], clearance: int, zones: Array,
		protected: Dictionary, allow_water: bool, axis: int) -> Array[Vector2i]:
	if sources.is_empty() or goals.is_empty():
		return []
	var goal_map := {}
	for g in goals:
		goal_map[g] = true
	if waypoints.is_empty():
		return _bfs_river_path(sources, goal_map, clearance, zones, protected,
			allow_water, axis)
	var path: Array[Vector2i] = []
	var first_goal := {waypoints[0]: true}
	var seg := _bfs_river_path(sources, first_goal, clearance, zones, protected,
		allow_water, axis)
	if seg.is_empty():
		return []
	path.append_array(seg)
	var current: Vector2i = waypoints[0]
	for i in range(1, waypoints.size()):
		var next_goal := {waypoints[i]: true}
		var one: Array[Vector2i] = [current]
		seg = _bfs_river_path(one, next_goal, clearance, zones, protected,
			allow_water, axis)
		if seg.is_empty():
			return []
		for j in range(1, seg.size()):
			path.append(seg[j])
		current = waypoints[i]
	var end_source: Array[Vector2i] = [current]
	seg = _bfs_river_path(end_source, goal_map, clearance, zones, protected,
		allow_water, axis)
	if seg.is_empty():
		return []
	for j in range(1, seg.size()):
		path.append(seg[j])
	return path


func _find_winding_edge_path(vertical: bool, start_at_end: bool, clearance: int,
		zones: Array, protected: Dictionary, allow_water: bool) -> Array[Vector2i]:
	var axis := 1 if vertical else 0
	var start_sources := _river_edge_cells(vertical, start_at_end, clearance,
		zones, protected, axis)
	var end_sources := _river_edge_cells(vertical, not start_at_end, clearance,
		zones, protected, axis)
	if start_sources.is_empty() or end_sources.is_empty():
		return []
	var cross_len := map_width if vertical else map_height
	var primary_len := map_height if vertical else map_width
	var primary_start := primary_len - 1 if start_at_end else 0
	var primary_end := 0 if start_at_end else primary_len - 1
	var cross_center := float(cross_len - 1) * 0.5
	var waypoints := _winding_waypoints(vertical, primary_start, primary_end,
		cross_center, cross_len, clearance, zones, protected, allow_water)
	return _build_river_via_waypoints(start_sources, end_sources, waypoints,
		clearance, zones, protected, allow_water, axis)


func _find_winding_lake_path(lake_cells: Array, clearance: int, zones: Array,
		protected: Dictionary) -> Array[Vector2i]:
	var info := _farthest_lake_edge(lake_cells)
	var center: Vector2 = info["center"]
	var edge: int = info["edge"]
	var vertical := edge >= 2
	var axis := 1 if vertical else 0
	var allow_water := true
	var sources := _lake_river_sources(lake_cells, clearance, zones, protected,
		allow_water, axis)
	if sources.is_empty():
		return []
	var goals: Array[Vector2i] = []
	if edge == 0:
		goals = _river_edge_cells(false, false, clearance, zones, protected, axis)
	elif edge == 1:
		goals = _river_edge_cells(false, true, clearance, zones, protected, axis)
	elif edge == 2:
		goals = _river_edge_cells(true, false, clearance, zones, protected, axis)
	else:
		goals = _river_edge_cells(true, true, clearance, zones, protected, axis)
	if goals.is_empty():
		return []
	var cross_len := map_width if vertical else map_height
	var primary_start := int(round(center.y if vertical else center.x))
	var primary_end := 0
	if edge == 1:
		primary_end = map_width - 1
	elif edge == 3:
		primary_end = map_height - 1
	var cross_center := center.x if vertical else center.y
	var waypoints := _winding_waypoints(vertical, primary_start, primary_end,
		cross_center, cross_len, clearance, zones, protected, allow_water)
	return _build_river_via_waypoints(sources, goals, waypoints, clearance,
		zones, protected, allow_water, axis)


func _random_dirs() -> Array[Vector2i]:
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	]
	for i in range(dirs.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: Vector2i = dirs[i]
		dirs[i] = dirs[j]
		dirs[j] = tmp
	return dirs


## 随机深度优先走出一条长而弯的通道，避免 BFS 总是给出直线
func _find_dfs_river_path(sources: Array[Vector2i], goals: Array[Vector2i],
		clearance: int, zones: Array, protected: Dictionary, allow_water: bool,
		axis: int, max_cells: int) -> Array[Vector2i]:
	if sources.is_empty() or goals.is_empty():
		return []
	var goal_map := {}
	for g in goals:
		goal_map[g] = true
	var start: Vector2i = sources[_rng.randi_range(0, sources.size() - 1)]
	var visited := {start: true}
	var parent := {start: Vector2i(-1, -1)}
	var stack: Array[Vector2i] = [start]
	var found := Vector2i(-1, -1)
	var visited_count := 1
	var sep_sq := int(RIVER_PATH_SEPARATION * RIVER_PATH_SEPARATION)
	while not stack.is_empty() and visited_count < max_cells:
		var cell: Vector2i = stack[stack.size() - 1]
		if goal_map.has(cell):
			found = cell
			break
		var pushed := false
		for d in _random_dirs():
			var n: Vector2i = cell + d
			if n.x < 0 or n.x >= map_width or n.y < 0 or n.y >= map_height:
				continue
			if visited.has(n):
				continue
			if not _river_cell_ok(n, clearance, zones, protected, allow_water, axis):
				continue
			var far := true
			for i in maxi(stack.size() - 2, 0):
				var old: Vector2i = stack[i]
				var ox := old.x - n.x
				var oy := old.y - n.y
				if ox * ox + oy * oy < sep_sq:
					far = false
					break
			if not far:
				continue
			visited[n] = true
			parent[n] = cell
			stack.append(n)
			visited_count += 1
			pushed = true
			break
		if not pushed:
			stack.pop_back()
	if found.x < 0:
		return []
	var path: Array[Vector2i] = []
	var cur := found
	while cur.x >= 0 and cur.y >= 0:
		path.append(cur)
		var prev: Vector2i = parent.get(cur, Vector2i(-1, -1))
		cur = prev
	path.reverse()
	return path


func _filter_middle_edge_cells(cells: Array[Vector2i], vertical: bool) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var cross_len := map_width if vertical else map_height
	var margin := int(float(cross_len) * 0.16)
	for c in cells:
		var cross := c.x if vertical else c.y
		if cross >= margin and cross < cross_len - margin:
			out.append(c)
	return out


func _find_dfs_edge_path(vertical: bool, start_at_end: bool, clearance: int,
		zones: Array, protected: Dictionary, allow_water: bool) -> Array[Vector2i]:
	var axis := 1 if vertical else 0
	var start_all := _river_edge_cells(vertical, start_at_end, clearance, zones,
		protected, axis)
	var goal_all := _river_edge_cells(vertical, not start_at_end, clearance, zones,
		protected, axis)
	var starts := _filter_middle_edge_cells(start_all, vertical)
	var goals := _filter_middle_edge_cells(goal_all, vertical)
	if starts.is_empty() or goals.is_empty():
		return []
	var best: Array[Vector2i] = []
	for attempt in 14:
		var path := _find_dfs_river_path(starts, goals, clearance, zones, protected,
			allow_water, axis, 300)
		if path.size() > best.size():
			best = path
	return best


func _find_dfs_lake_path(lake_cells: Array, clearance: int, zones: Array,
		protected: Dictionary) -> Array[Vector2i]:
	var info := _farthest_lake_edge(lake_cells)
	var edge: int = info["edge"]
	var vertical := edge >= 2
	var axis := 1 if vertical else 0
	var sources := _lake_river_sources(lake_cells, clearance, zones, protected, true, axis)
	if sources.is_empty():
		return []
	var goals_all: Array[Vector2i] = []
	if edge == 0:
		goals_all = _river_edge_cells(false, false, clearance, zones, protected, axis)
	elif edge == 1:
		goals_all = _river_edge_cells(false, true, clearance, zones, protected, axis)
	elif edge == 2:
		goals_all = _river_edge_cells(true, false, clearance, zones, protected, axis)
	else:
		goals_all = _river_edge_cells(true, true, clearance, zones, protected, axis)
	var goals := _filter_middle_edge_cells(goals_all, vertical)
	if goals.is_empty():
		goals = goals_all
	if goals.is_empty():
		return []
	var best: Array[Vector2i] = []
	for attempt in 16:
		var path := _find_dfs_river_path(sources, goals, clearance, zones, protected,
			true, axis, 300)
		if path.size() > best.size():
			best = path
	return best


func _river_growth_ok(cell: Vector2i, zones: Array, protected: Dictionary) -> bool:
	return _river_fill_ok(cell, zones, protected)


func _river_path_band(path: Array, radius: int) -> Dictionary:
	var band := {}
	var radius_sq := radius * radius
	for c_raw in path:
		var c: Vector2i = c_raw
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if dx * dx + dy * dy > radius_sq:
					continue
				var n := c + Vector2i(dx, dy)
				if n.x < 0 or n.x >= map_width or n.y < 0 or n.y >= map_height:
					continue
				band[n] = true
	return band


## 把河道继续向周围草地扩散到目标面积，仍只占普通草地
func _grow_river_cells(fills: Dictionary, target: int, zones: Array,
		protected: Dictionary, band := {}) -> Dictionary:
	var cells := fills.duplicate()
	if cells.size() >= target:
		return cells
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var frontier: Array[Vector2i] = []
	var queued := {}
	for c in cells:
		var cell: Vector2i = c
		for d in dirs:
			var n: Vector2i = cell + d
			if cells.has(n) or queued.has(n):
				continue
			if band.is_empty() or band.has(n):
				if _river_growth_ok(n, zones, protected):
					queued[n] = true
					frontier.append(n)
	while cells.size() < target and not frontier.is_empty():
		var idx := _rng.randi_range(0, frontier.size() - 1)
		var cell: Vector2i = frontier[idx]
		frontier[idx] = frontier[frontier.size() - 1]
		frontier.pop_back()
		if cells.has(cell) or not _river_growth_ok(cell, zones, protected):
			continue
		cells[cell] = true
		for d in dirs:
			var n: Vector2i = cell + d
			if cells.has(n) or queued.has(n):
				continue
			if band.is_empty() or band.has(n):
				if _river_growth_ok(n, zones, protected):
					queued[n] = true
					frontier.append(n)
	return cells


func _grow_river_along_path(fills: Dictionary, path: Array, target: int,
		zones: Array, protected: Dictionary) -> Dictionary:
	var cells := fills.duplicate()
	if cells.size() >= target:
		return cells
	for radius_raw in [3, 4, 5, 6, 7, 8]:
		var radius: int = radius_raw
		var band := _river_path_band(path, radius)
		cells = _grow_river_cells(cells, target, zones, protected, band)
		if cells.size() >= target:
			break
	return cells


func _sort_river_candidates(a: Dictionary, b: Dictionary) -> bool:
	var pa: Array = a["path"]
	var pb: Array = b["path"]
	return pa.size() > pb.size()


## 河道中心线不能和自己贴得太近，否则扩宽后会糊成一大片水
func _path_self_clear(path: Array, min_sep: float) -> bool:
	var sep_sq := int(min_sep * min_sep)
	var count := path.size()
	# 相邻路径点本来就靠在一起，必须跳过足够长的路径段再检查“回头贴住”
	var min_index_gap := int(ceil(min_sep)) + 2
	for i in count:
		var a: Vector2i = path[i]
		for j in range(i + min_index_gap, count):
			var b: Vector2i = path[j]
			var dx := a.x - b.x
			var dy := a.y - b.y
			if dx * dx + dy * dy < sep_sq:
				return false
	return true


## 去掉折线连接时产生的自交环，留下一条干净细线
func _erase_path_loops(path: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var index_by_cell := {}
	for c_raw in path:
		var c: Vector2i = c_raw
		if index_by_cell.has(c):
			var keep: int = index_by_cell[c]
			while out.size() > keep + 1:
				var removed: Vector2i = out[out.size() - 1]
				index_by_cell.erase(removed)
				out.pop_back()
		else:
			index_by_cell[c] = out.size()
			out.append(c)
	return out


func _filter_river_entries(entries: Array, min_sep: float) -> Array:
	var out: Array = []
	for entry in entries:
		var path := _erase_path_loops(entry["path"])
		if path.size() < 20 or path.size() > _max_river_path_len:
			continue
		if not _path_self_clear(path, min_sep):
			continue
		out.append({"path": path, "cl": entry["cl"]})
	return out


func _river_path_raw_ok(fills: Dictionary, path_size: int, clearance: int) -> bool:
	if path_size <= 0:
		return false
	var target_ratio := float(2 * clearance + 1)
	var ratio := float(fills.size()) / float(path_size)
	return ratio >= target_ratio * 0.6


## 先沿细线扩水；宽度按传入顺序尝试，始终只沿细线展开
func _try_commit_raw_river(entries: Array, zones: Array, protected: Dictionary,
		radii: Array) -> bool:
	for radius_raw in radii:
		var radius: int = radius_raw
		var best_path: Array = []
		var best_fills := {}
		for entry in entries:
			var path: Array = entry["path"]
			if path.size() < 60 or path.size() > _max_river_path_len:
				continue
			var fills := _river_fill_cells(path, radius, zones, protected)
			if fills.size() < _target_river_area:
				continue
			if not _river_path_raw_ok(fills, path.size(), radius):
				continue
			if best_fills.is_empty() or fills.size() < best_fills.size() \
					or (fills.size() == best_fills.size() and path.size() > best_path.size()):
				best_path = path
				best_fills = fills
		if not best_fills.is_empty():
			_commit_river_path(best_fills, best_path, radius, best_fills.size())
			return true
	return false


func _commit_river_path(fills: Dictionary, path: Array, clearance: int,
		raw_area: int) -> void:
	_river_path_points.clear()
	for c in path:
		_river_path_points.append(c)
	_river_path_len = path.size()
	_river_clearance = clearance
	_river_fill_area = raw_area
	_commit_river(fills)


## 直接在空地上画一条大波长正弦细线，再沿它扩宽；天然不会自交成水团
func _make_river_anchors(cross_len: int, margin: int) -> Array[Vector2]:
	var lo := float(margin)
	var hi := float(cross_len - 1 - margin)
	if hi - lo < 6.0:
		return []
	var count := _rng.randi_range(4, 7)
	var anchors: Array[Vector2] = []
	anchors.append(Vector2(0.0, _rng.randf_range(lo, hi)))
	var spacing := 1.0 / float(count - 1)
	for i in range(1, count - 1):
		var base_t := float(i) * spacing
		var jitter := _rng.randf_range(-0.35, 0.35) * spacing
		var t := clampf(base_t + jitter, 0.04, 0.96)
		anchors.append(Vector2(t, _rng.randf_range(lo, hi)))
	anchors.append(Vector2(1.0, _rng.randf_range(lo, hi)))
	return anchors


func _sample_river_curve(anchors: Array[Vector2], t: float) -> float:
	var idx := 0
	while idx < anchors.size() - 2 and t > anchors[idx + 1].x:
		idx += 1
	var a1: Vector2 = anchors[idx]
	var a2: Vector2 = anchors[idx + 1]
	var p0 := anchors[maxi(idx - 1, 0)].y
	var p1 := a1.y
	var p2 := a2.y
	var p3 := anchors[mini(idx + 2, anchors.size() - 1)].y
	var span := a2.x - a1.x
	var u := 0.0 if span <= 0.001 else clampf((t - a1.x) / span, 0.0, 1.0)
	var u2 := u * u
	var u3 := u2 * u
	return 0.5 * (2.0 * p1 + (-p0 + p2) * u \
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2 \
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3)


func _build_irregular_river_path(vertical: bool, anchors: Array[Vector2],
		margin: int) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var primary_len := map_height if vertical else map_width
	var cross_len := map_width if vertical else map_height
	var prev_cross := -1
	for p in primary_len:
		var t := float(p) / float(maxi(primary_len - 1, 1))
		var raw_cross := _sample_river_curve(anchors, t)
		var target := clampi(int(round(raw_cross)), margin, cross_len - 1 - margin)
		if p == 0:
			path.append(Vector2i(target, 0) if vertical else Vector2i(0, target))
			prev_cross = target
			continue
		var step := 1 if target >= prev_cross else -1
		var cross := prev_cross
		while true:
			path.append(Vector2i(cross, p) if vertical else Vector2i(p, cross))
			if cross == target:
				break
			cross += step
		prev_cross = target
	return path


func _random_edge_cell(edge: int, margin: int) -> Vector2i:
	match edge:
		0:
			return Vector2i(_rng.randi_range(margin, map_width - 1 - margin), 0)
		1:
			return Vector2i(map_width - 1,
				_rng.randi_range(margin, map_height - 1 - margin))
		2:
			return Vector2i(_rng.randi_range(margin, map_width - 1 - margin),
				map_height - 1)
		_:
			return Vector2i(0, _rng.randi_range(margin, map_height - 1 - margin))


func _sample_catmull2d(points: Array[Vector2], t: float) -> Vector2:
	var n := points.size()
	if n == 0:
		return Vector2.ZERO
	if n == 1:
		return points[0]
	var scaled := clampf(t, 0.0, 1.0) * float(n - 1)
	var idx := mini(int(floor(scaled)), n - 2)
	var u := scaled - float(idx)
	var p0: Vector2 = points[maxi(idx - 1, 0)]
	var p1: Vector2 = points[idx]
	var p2: Vector2 = points[idx + 1]
	var p3: Vector2 = points[mini(idx + 2, n - 1)]
	var u2 := u * u
	var u3 := u2 * u
	return 0.5 * (2.0 * p1 + (-p0 + p2) * u \
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2 \
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3)


func _build_curve_river_path(start_cell: Vector2i, end_cell: Vector2i,
		margin: int) -> Array[Vector2i]:
	var start := Vector2(start_cell)
	var finish := Vector2(end_cell)
	var delta := finish - start
	if delta.length() < 1.0:
		return []
	var perp := Vector2(-delta.y, delta.x).normalized()
	var count := _rng.randi_range(5, 8)
	var max_off := minf(float(map_width), float(map_height)) \
		* _rng.randf_range(0.18, 0.45)
	var ctrl: Array[Vector2] = [start]
	for i in range(1, count - 1):
		var t := float(i) / float(count - 1)
		var p := start + delta * t + perp * _rng.randf_range(-max_off, max_off)
		p.x = clampf(p.x, float(margin), float(map_width - 1 - margin))
		p.y = clampf(p.y, float(margin), float(map_height - 1 - margin))
		ctrl.append(p)
	ctrl.append(finish)

	var samples := clampi(int(delta.length() * 5.0), 100, 600)
	var path: Array[Vector2i] = [start_cell]
	var prev := start_cell
	for i in range(1, samples + 1):
		var t := float(i) / float(samples)
		var p := _sample_catmull2d(ctrl, t)
		var cell := Vector2i(
			clampi(roundi(p.x), margin, map_width - 1 - margin),
			clampi(roundi(p.y), margin, map_height - 1 - margin))
		while prev.x != cell.x:
			prev.x += 1 if cell.x > prev.x else -1
			path.append(prev)
		while prev.y != cell.y:
			prev.y += 1 if cell.y > prev.y else -1
			path.append(prev)
	while prev.x != end_cell.x:
		prev.x += 1 if end_cell.x > prev.x else -1
		path.append(prev)
	while prev.y != end_cell.y:
		prev.y += 1 if end_cell.y > prev.y else -1
		path.append(prev)
	return path


func _make_meander_crosses(count: int, cross_len: int, start_cross: int,
		end_cross: int, margin: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	var lo := float(margin)
	var hi := float(cross_len - 1 - margin)
	var anchors: Array[Vector2] = [Vector2(0.0, float(start_cross))]
	var swings := _rng.randi_range(3, 5)
	var base_t := 1.0 / float(swings + 1)
	var first_low := _rng.randf() < 0.5
	# 整条河整体偏向一侧，避免左右镜像的对称 S 形
	var side_bias := _rng.randf_range(-0.20, 0.20)
	for i in range(1, swings + 1):
		var t := clampf(float(i) * base_t
			+ _rng.randf_range(-0.15, 0.15) * base_t, 0.06, 0.94)
		var low := lo + (hi - lo) * clampf(
			_rng.randf_range(0.02, 0.40) + side_bias, 0.01, 0.48)
		var high := lo + (hi - lo) * clampf(
			_rng.randf_range(0.60, 0.98) + side_bias, 0.52, 0.99)
		var use_low := first_low if (i % 2) == 1 else not first_low
		var cross := low if use_low else high
		anchors.append(Vector2(t, cross))
	anchors.append(Vector2(1.0, float(end_cross)))
	for i in count:
		var t := float(i) / float(maxi(count - 1, 1))
		out[i] = clampf(_sample_river_curve(anchors, t), lo, hi)
	return out


## 主线往一个方向单调推进，横坐标用随机平滑曲线摆动，保证不会自己缠成水团
func _build_meander_river_path(start_cell: Vector2i, end_cell: Vector2i,
		margin: int) -> Array[Vector2i]:
	var dx := end_cell.x - start_cell.x
	var dy := end_cell.y - start_cell.y
	var vertical := absi(dy) >= absi(dx)
	var primary_start := start_cell.y if vertical else start_cell.x
	var primary_end := end_cell.y if vertical else end_cell.x
	if primary_start == primary_end:
		return []
	var primary_len := absi(primary_end - primary_start) + 1
	var cross_len := map_width if vertical else map_height
	var start_cross := start_cell.x if vertical else start_cell.y
	var end_cross := end_cell.x if vertical else end_cell.y
	var crosses := _make_meander_crosses(primary_len, cross_len,
		start_cross, end_cross, margin)
	var dir_primary := 1 if primary_end > primary_start else -1
	var path: Array[Vector2i] = []
	var prev_cross := start_cross
	for i in primary_len:
		var primary := primary_start + i * dir_primary
		if i == 0:
			path.append(start_cell)
			continue
		var cross: int
		if i == primary_len - 1:
			cross = end_cross
		else:
			cross = clampi(roundi(crosses[i]), margin, cross_len - 1 - margin)
		path.append(Vector2i(prev_cross, primary) if vertical
			else Vector2i(primary, prev_cross))
		var step := 1 if cross >= prev_cross else -1
		var c := prev_cross
		while c != cross:
			c += step
			path.append(Vector2i(c, primary) if vertical
				else Vector2i(primary, c))
		prev_cross = cross
	return path


## 河宽只做低频长波变化，避免沿着河道来回一宽一窄地抖
func _make_river_width_profile(path_len: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if path_len <= 0:
		return out
	var base := _rng.randf_range(1.9, 2.3)
	var wave1 := _rng.randf_range(0.08, 0.18)
	var freq1 := _rng.randf_range(0.6, 1.2)
	var phase1 := _rng.randf_range(0.0, TAU)
	var wave2 := _rng.randf_range(0.02, 0.06)
	var freq2 := _rng.randf_range(2.0, 3.0)
	var phase2 := _rng.randf_range(0.0, TAU)
	for i in path_len:
		var t := float(i) / float(maxi(path_len - 1, 1))
		var radius := base + wave1 * sin(TAU * freq1 * t + phase1) \
			+ wave2 * sin(TAU * freq2 * t + phase2)
		out.append(clampf(radius, 1.3, 3.1))
	# 轻微平滑，消掉采样棱角即可，不再靠限速硬压
	for pass_i in 3:
		var smoothed := PackedFloat32Array()
		smoothed.resize(out.size())
		for i in out.size():
			var prev := out[maxi(i - 1, 0)]
			var next := out[mini(i + 1, out.size() - 1)]
			smoothed[i] = clampf((prev + out[i] * 2.0 + next) * 0.25, 1.3, 3.1)
		out = smoothed
	return out


## 河流整体越像左右镜像、越贴近中线，评分越差，避免生成轴对称水带
func _river_symmetry_penalty(fills: Dictionary, start_cell: Vector2i,
		end_cell: Vector2i) -> float:
	var penalty := 0.0
	var mirror_hits := 0
	for cell in fills:
		if fills.has(Vector2i(map_width - 1 - cell.x, cell.y)):
			mirror_hits += 1
	var mirror := float(mirror_hits) / float(maxi(fills.size(), 1))
	if mirror > 0.35:
		penalty += (mirror - 0.35) * 30.0
	var dx := absi(end_cell.x - start_cell.x)
	var dy := absi(end_cell.y - start_cell.y)
	if dy > dx * 2:
		var mean_x := 0.0
		for cell in fills:
			mean_x += cell.x
		mean_x /= float(maxi(fills.size(), 1))
		if absf(mean_x - (map_width - 1) * 0.5) < map_width * 0.05:
			penalty += 2.0
	elif dx > dy * 2:
		var mean_y := 0.0
		for cell in fills:
			mean_y += cell.y
		mean_y /= float(maxi(fills.size(), 1))
		if absf(mean_y - (map_height - 1) * 0.5) < map_height * 0.05:
			penalty += 2.0
	return penalty


func _river_fill_variable(path: Array[Vector2i], widths: PackedFloat32Array,
		zones: Array, protected: Dictionary) -> Dictionary:
	var fills := {}
	var count := mini(path.size(), widths.size())
	for i in count:
		var cell: Vector2i = path[i]
		var radius := widths[i]
		var radius_sq := radius * radius
		var reach := int(ceil(radius))
		for dx in range(-reach, reach + 1):
			for dy in range(-reach, reach + 1):
				if dx * dx + dy * dy > radius_sq:
					continue
				var n := cell + Vector2i(dx, dy)
				if n.x < 0 or n.x >= map_width or n.y < 0 or n.y >= map_height:
					continue
				if _water_cells.has(n):
					continue
				if _river_fill_ok(n, zones, protected):
					fills[n] = true
	return fills


func _river_line_ok(path: Array[Vector2i], allow_lakes: bool) -> bool:
	for c in path:
		if _castle_water_cells.has(c):
			return false
		if _is_dry_grass(c):
			if _river_avoid_water:
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						if _water_cells.has(c + Vector2i(dx, dy)):
							return false
			continue
		if allow_lakes and _water_cells.has(c):
			continue
		return false
	return true


func _find_irregular_river_candidate(zones: Array,
		protected: Dictionary) -> Dictionary:
	# 任意两条地图边缘之间画随机控制点曲线，宽度 3~10 格平滑变化
	var var_fills := {}
	var var_path: Array[Vector2i] = []
	var var_score := 99999.0
	var min_span := float(mini(map_width, map_height)) * 0.45
	for attempt in 320:
		var start_edge := _rng.randi_range(0, 3)
		var end_edge := (start_edge + _rng.randi_range(1, 3)) % 4
		var margin := 6
		var start_cell := _random_edge_cell(start_edge, margin)
		var end_cell := _random_edge_cell(end_edge, margin)
		if Vector2(start_cell).distance_to(Vector2(end_cell)) < min_span:
			continue
		var path := _build_meander_river_path(start_cell, end_cell, margin)
		var straight := Vector2(start_cell).distance_to(Vector2(end_cell))
		if path.size() < 100 or path.size() < int(straight * 1.25) \
				or path.size() > _max_river_candidate_len:
			continue
		var allow_lakes := not _river_avoid_water and attempt >= 160
		if not _river_line_ok(path, allow_lakes):
			continue
		var widths := _make_river_width_profile(path.size())
		var fills := _river_fill_variable(path, widths, zones, protected)
		if fills.size() < _target_river_area:
			continue
		var ratio := float(fills.size()) / float(maxi(path.size(), 1))
		var score := absf(ratio - 4.8)
		# 水域面积别超过单条河的目标太多
		score += absf(float(fills.size() - _target_river_area)) \
			/ float(maxi(_target_river_area, 1)) * 1.5
		score += _river_symmetry_penalty(fills, start_cell, end_cell)
		# 对穿整张图的河最容易形成中轴对称的“水墙”，轻微降权
		if (start_edge + 2) % 4 == end_edge:
			score += 1.5
		if path.size() < _river_short_path:
			score += float(_river_short_path - path.size()) / 40.0
		if fills.size() > _river_full_area:
			score += float(fills.size() - _river_full_area) / 400.0
		if var_fills.is_empty() or score < var_score \
				or (absf(score - var_score) < 0.01 and path.size() > var_path.size()):
			var_fills = fills
			var_path = path
			var_score = score
	if not var_fills.is_empty():
		return {"fills": var_fills, "path": var_path,
			"radius": 0, "raw": var_fills.size()}

	# 极端情况下退回固定宽度，保证仍有河
	for radius_raw in [2, 3]:
		var radius: int = radius_raw
		var best_fills := {}
		var best_path: Array[Vector2i] = []
		for attempt in 140:
			var start_edge := _rng.randi_range(0, 3)
			var end_edge := (start_edge + _rng.randi_range(1, 3)) % 4
			var margin := radius + 3
			var start_cell := _random_edge_cell(start_edge, margin)
			var end_cell := _random_edge_cell(end_edge, margin)
			if Vector2(start_cell).distance_to(Vector2(end_cell)) < min_span:
				continue
			var path := _build_meander_river_path(start_cell, end_cell, margin)
			if path.size() < 60 or path.size() > _max_river_candidate_len:
				continue
			var allow_lakes := not _river_avoid_water and attempt >= 90
			if not _river_line_ok(path, allow_lakes):
				continue
			var fills := _river_fill_cells(path, radius, zones, protected)
			if fills.size() < _target_river_area:
				continue
			if best_fills.is_empty() or fills.size() < best_fills.size():
				best_fills = fills
				best_path = path
		if not best_fills.is_empty():
			return {"fills": best_fills, "path": best_path,
				"radius": radius, "raw": best_fills.size()}
	return {}


func _place_river(zones: Array, protected: Dictionary) -> void:
	_river_area = 0
	_river_path_points.clear()
	_river_path_len = 0
	_river_clearance = 0
	_river_fill_area = 0
	var line := _find_irregular_river_candidate(zones, protected)
	if not line.is_empty():
		var line_path: Array[Vector2i] = line["path"]
		_commit_river_path(line["fills"], line_path, int(line["radius"]),
			int(line["raw"]))
		return
	var use_lake := not _river_avoid_water and not _lake_groups.is_empty() and _rng.randf() < 0.5
	var lake_cells: Array = []
	if use_lake:
		lake_cells = _lake_groups[_rng.randi_range(0, _lake_groups.size() - 1)]
	var entries: Array = []
	# 几何折线优先：先画一条联通细线，再沿它扩宽
	for cl_raw in [2, 1]:
		var cl: int = cl_raw
		if use_lake:
			var lake_path := _find_winding_lake_path(lake_cells, cl, zones, protected)
			if not lake_path.is_empty():
				entries.append({"path": lake_path, "cl": cl})
			var lake_short := _find_lake_river_path(lake_cells, cl, zones, protected)
			if not lake_short.is_empty():
				entries.append({"path": lake_short, "cl": cl})
		for allow_raw in [false, true]:
			if allow_raw and _river_avoid_water:
				continue
			var allow_water: bool = allow_raw
			for vert_raw in [true, false]:
				var vertical: bool = vert_raw
				for start_raw in [true, false]:
					var start: bool = start_raw
					var path := _find_winding_edge_path(vertical, start, cl, zones,
						protected, allow_water)
					if not path.is_empty():
						entries.append({"path": path, "cl": cl})
			for vert_raw in [true, false]:
				var vert: bool = vert_raw
				var path := _find_edge_river_path(vert, cl, zones, protected,
					allow_water)
				if not path.is_empty():
					entries.append({"path": path, "cl": cl})
	var strict_entries := _filter_river_entries(entries, RIVER_PATH_SEPARATION)
	if _try_commit_raw_river(strict_entries, zones, protected, [2, 3, 4]):
		return
	var relaxed_entries := _filter_river_entries(entries, RELAXED_RIVER_SEPARATION)
	if _try_commit_raw_river(relaxed_entries, zones, protected, [1, 2, 3, 4]):
		return

	# 折线都被挡死时，才用随机 DFS 补一条自避让的弯线
	var dfs_entries: Array = []
	for cl_raw in [2, 1]:
		var cl: int = cl_raw
		if use_lake:
			var lake_path := _find_dfs_lake_path(lake_cells, cl, zones, protected)
			if not lake_path.is_empty():
				dfs_entries.append({"path": lake_path, "cl": cl})
		for allow_raw in [false, true]:
			if allow_raw and _river_avoid_water:
				continue
			var allow_water: bool = allow_raw
			for vert_raw in [true, false]:
				var vertical: bool = vert_raw
				for start_raw in [true, false]:
					var start: bool = start_raw
					var path := _find_dfs_edge_path(vertical, start, cl, zones,
						protected, allow_water)
					if not path.is_empty():
						dfs_entries.append({"path": path, "cl": cl})
	var dfs_strict := _filter_river_entries(dfs_entries, RIVER_PATH_SEPARATION)
	if _try_commit_raw_river(dfs_strict, zones, protected, [2, 3, 4]):
		return
	var dfs_relaxed := _filter_river_entries(dfs_entries, RELAXED_RIVER_SEPARATION)
	if _try_commit_raw_river(dfs_relaxed, zones, protected, [1, 2, 3, 4]):
		return

	# 面积还差一点时，只沿最长的几条线附近小范围补宽
	var growth_entries: Array = []
	for entry in relaxed_entries:
		growth_entries.append(entry)
	for entry in dfs_relaxed:
		growth_entries.append(entry)
	growth_entries.sort_custom(_sort_river_candidates)
	var best_fills := {}
	var best_path: Array = []
	var best_raw := -1
	var best_len := 0
	var checked := 0
	for entry in growth_entries:
		if checked >= 12:
			break
		var path: Array = entry["path"]
		var fills := _river_fill_cells(path, 1, zones, protected)
		if fills.is_empty():
			continue
		var grown := _grow_river_along_path(fills, path, _target_river_area,
			zones, protected)
		checked += 1
		var better := best_fills.is_empty()
		if not better and grown.size() != best_fills.size():
			better = grown.size() > best_fills.size()
		elif not better and fills.size() != best_raw:
			better = fills.size() > best_raw
		elif not better:
			better = path.size() > best_len
		if better:
			best_fills = grown
			best_path = path
			best_raw = fills.size()
			best_len = path.size()
		if grown.size() >= _target_river_area:
			_commit_river_path(grown, path, 1, fills.size())
			return
	if not best_fills.is_empty():
		_commit_river_path(best_fills, best_path, 1, best_raw)


# ---------- 绘制与放置 ----------

func _paint() -> void:
	_ensure_grass_source()
	_ensure_stair_mask_source()
	_ensure_water_source()
	_ensure_shore_source()
	_ground.clear()

	var base := TileMapLayer.new()
	base.name = "terrain_base"
	base.tile_set = _ground.tile_set
	base.z_index = -2
	get_parent().call_deferred("add_child", base)

	var wall_layer := TileMapLayer.new()
	wall_layer.name = "walls"
	wall_layer.tile_set = _ground.tile_set
	wall_layer.z_index = -1
	get_parent().call_deferred("add_child", wall_layer)

	# 高台顶面参与 Y 排序：单位站在 G 上或从后侧楼梯下去时会被草地挡住下半身
	var top_fg := TileMapLayer.new()
	top_fg.name = "plateau_foreground"
	top_fg.tile_set = _ground.tile_set
	top_fg.z_index = 1
	get_parent().call_deferred("add_child", top_fg)
	get_parent().y_sort_enabled = true

	var map_rect := Rect2i(0, 0, map_width, map_height)
	for y in map_height:
		for x in map_width:
			var cell := Vector2i(x, y)
			var on_border := x == 0 or x == map_width - 1 or y == 0 or y == map_height - 1
			var wn := _water_cells.has(cell + Vector2i(0, -1))
			var ws := _water_cells.has(cell + Vector2i(0, 1))
			var ww := _water_cells.has(cell + Vector2i(-1, 0))
			var we := _water_cells.has(cell + Vector2i(1, 0))
			var adjacent_water := wn or ws or ww or we
			# 水边的陆地下面垫水，让草地边缘的透明部分露出水色
			base.set_cell(cell, _water_source if adjacent_water else _grass_source,
				Vector2i.ZERO)
			if _water_cells.has(cell):
				_ground.set_cell(cell, _water_source, Vector2i.ZERO)
			elif on_border:
				# 外圈草地同样要按相邻水域切边：地图外和邻水方向都算“没有地面”
				var has_n := map_rect.has_point(cell + Vector2i(0, -1)) and not wn
				var has_s := map_rect.has_point(cell + Vector2i(0, 1)) and not ws
				var has_w := map_rect.has_point(cell + Vector2i(-1, 0)) and not ww
				var has_e := map_rect.has_point(cell + Vector2i(1, 0)) and not we
				_ground.set_cell(cell, _shore_source,
					_ground_edge_atlas(has_n, has_s, has_w, has_e))
			elif _stair_bg.has(cell):
				_ground.set_cell(cell, 0, _stair_bg[cell])
			elif int(_cells[y][x]) == Kind.GROUND:
				if adjacent_water:
					_ground.set_cell(cell, _shore_source,
						_ground_edge_atlas(not wn, not ws, not ww, not we))
				else:
					_ground.set_cell(cell, _grass_source, Vector2i.ZERO)

	for cell in _top_tiles:
		wall_layer.set_cell(cell, 0, _top_tiles[cell])
	for cell in _occluder_g:
		if _top_tiles.has(cell):
			top_fg.set_cell(cell, 0, _top_tiles[cell])
	for cell in _wall_tiles:
		var src := _stair_mask_source if _masked_stair_cells.has(cell) else 0
		wall_layer.set_cell(cell, src, _wall_tiles[cell])


## 楼梯贴图：抠掉斜坡块里的岩石，只留草三角
func _ensure_stair_mask_source() -> void:
	if _stair_mask_source >= 0:
		return
	if _masked_stair_cells.is_empty():
		_stair_mask_source = 0
		return
	var tex: Texture2D = null
	if ResourceLoader.exists(STAIR_MASK_TEXTURE_PATH):
		tex = load(STAIR_MASK_TEXTURE_PATH)
	if tex == null:
		var atlas := _atlas_source()
		if atlas == null:
			_stair_mask_source = 0
			return
		var img := atlas.texture.get_image().duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		for coords in [RAMP_LEFT_TOP, RAMP_LEFT_BOTTOM, RAMP_RIGHT_TOP, RAMP_RIGHT_BOTTOM]:
			_mask_stair_rock(img, coords)
		_compose_stair_mid(img, RAMP_LEFT_TOP, RAMP_LEFT_BOTTOM, STAIR_MID_LEFT)
		_compose_stair_mid(img, RAMP_RIGHT_TOP, RAMP_RIGHT_BOTTOM, STAIR_MID_RIGHT)
		_stair_mask_image = img
		tex = ImageTexture.create_from_image(img)
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(64, 64)
	var size: Vector2i = tex.get_size()
	for y in int(size.y / 64):
		for x in int(size.x / 64):
			src.create_tile(Vector2i(x, y))
	_stair_mask_source = _ground.tile_set.add_source(src)


func _compose_stair_mid(img: Image, top_coords: Vector2i,
		bottom_coords: Vector2i, dest_coords: Vector2i) -> void:
	var t := top_coords * 64
	var b := bottom_coords * 64
	var d := dest_coords * 64
	for y in 64:
		for x in 64:
			var pt := img.get_pixel(t.x + x, t.y + y)
			var pb := img.get_pixel(b.x + x, b.y + y)
			var out := pt if pt.a >= pb.a else pb
			img.set_pixel(d.x + x, d.y + y, out)


func _mask_stair_rock(img: Image, coords: Vector2i) -> void:
	var origin := coords * 64
	for y in 64:
		for x in 64:
			var p := img.get_pixel(origin.x + x, origin.y + y)
			if p.a <= 0.05:
				continue
			var dark_outline := p.r < 0.35 and p.g < 0.4 and p.b < 0.45
			if p.b > p.g and not dark_outline:
				img.set_pixel(origin.x + x, origin.y + y, Color(0, 0, 0, 0))


func _ensure_grass_source() -> void:
	if _grass_source >= 0:
		return
	var atlas := _atlas_source()
	if atlas == null:
		_grass_source = 0
		return
	# 整张地图先铺满草地。用 AtlasTexture 引用原图集，烘焙存盘后不会丢图
	var patch := AtlasTexture.new()
	patch.atlas = atlas.texture
	patch.region = Rect2(GRASS_REGION)
	var src := TileSetAtlasSource.new()
	src.texture = patch
	src.texture_region_size = Vector2i(64, 64)
	src.create_tile(Vector2i.ZERO)
	_grass_source = _ground.tile_set.add_source(src)


func _atlas_source() -> TileSetAtlasSource:
	return _ground.tile_set.get_source(0) as TileSetAtlasSource


func _ensure_water_source() -> void:
	if _water_source >= 0:
		return
	var src := TileSetAtlasSource.new()
	src.texture = WATER_TEXTURE
	src.texture_region_size = Vector2i(64, 64)
	src.create_tile(Vector2i.ZERO)
	_water_source = _ground.tile_set.add_source(src)


## 岸边草地用一份不带物理碰撞的图集，避免地面边缘的碰撞条挡住单位上下岸
func _ensure_shore_source() -> void:
	if _shore_source >= 0:
		return
	var atlas := _atlas_source()
	if atlas == null:
		_shore_source = 0
		return
	var src := TileSetAtlasSource.new()
	src.texture = atlas.texture
	src.texture_region_size = Vector2i(64, 64)
	var size: Vector2i = atlas.texture.get_size()
	for y in int(size.y / 64):
		for x in int(size.x / 64):
			src.create_tile(Vector2i(x, y))
	_shore_source = _ground.tile_set.add_source(src)


## 地面草地遇到水域时，用左侧 4x4 地面草边缘组
func _ground_edge_atlas(has_n: bool, has_s: bool, has_w: bool, has_e: bool) -> Vector2i:
	return _edge_atlas(has_n, has_s, has_w, has_e) - Vector2i(5, 0)


# ---------- 中立塔楼 ----------

## 塔身约 2x3 格，四周要留空地，且不能把两座城堡之间的通道堵死
func _can_place_neutral_tower(cell: Vector2i, zones: Array, protected: Dictionary,
		left: Vector2i, right: Vector2i) -> bool:
	# 建筑碰撞范围比格心大一圈，金矿、楼梯和保护区要多留出两格
	for dx in range(-2, 3):
		for dy in range(-3, 4):
			var outer := cell + Vector2i(dx, dy)
			if _mine_cells.has(outer) or _stair_cells.has(outer) or protected.has(outer):
				return false
	for dx in range(-1, 2):
		for dy in range(-2, 2):
			var c := cell + Vector2i(dx, dy)
			if not _is_plain_ground(c):
				return false
			if _stone_cells.has(c) or _water_cells.has(c):
				return false
			if _in_zones(c, zones) or _bush_cells.has(c):
				return false
	# 入口在塔心下方约 2.5 格，入口周围必须是平地：
	# 正下方紧挨高台的话，士兵会先绕上高台再进塔
	for dx in range(-1, 2):
		for dy in range(2, 5):
			var entry := cell + Vector2i(dx, dy)
			if _stair_cells.has(entry) or not _is_plain_ground(entry):
				return false
			if _stone_cells.has(entry) or _water_cells.has(entry) or _bush_cells.has(entry):
				return false
			if _in_zones(entry, zones):
				return false
	for other in _neutral_tower_cells:
		if maxi(absi(cell.x - other.x), absi(cell.y - other.y)) < 10:
			return false
	# 按建筑碰撞体积再放大一圈，检查主通路仍然连通
	var footprint := {}
	for dx in range(-1, 2):
		for dy in range(-2, 3):
			footprint[cell + Vector2i(dx, dy)] = true
	return _route_connected(left + Vector2i(0, 2), right + Vector2i(0, 2), footprint)


## 在双方城堡之间的开阔地上分散放几座中立塔
func _place_neutral_towers(left: Vector2i, right: Vector2i) -> void:
	var count := _scaled_count(neutral_tower_count, 0)
	if count <= 0:
		return
	var zones := [_castle_zone(left), _castle_zone(right)]
	var protected := _stair_protected_cells()
	var mid_x := int(map_width / 2)
	var spread := maxi(1, roundi(16.0 * _linear_scale))
	var span := maxi(1, count)
	for i in count:
		var y_min := 7 + int(float(map_height - 14) * float(i) / float(span))
		var y_max := 7 + int(float(map_height - 14) * float(i + 1) / float(span)) - 1
		y_max = maxi(y_max, y_min)
		var cell := Vector2i(-1, -1)
		# 先在自己的纵向分段里找，找不到再在中间区域兜底
		for _attempt in 120:
			var candidate := Vector2i(
				_rng.randi_range(mid_x - spread, mid_x + spread),
				_rng.randi_range(y_min, mini(y_max, map_height - 8)))
			if _can_place_neutral_tower(candidate, zones, protected, left, right):
				cell = candidate
				break
		if cell.x < 0:
			# 中间区域实在放不下时，退到全图找，但仍避开城堡区
			for _attempt in 800:
				var candidate := Vector2i(
					_rng.randi_range(8, map_width - 9),
					_rng.randi_range(7, map_height - 8))
				if _can_place_neutral_tower(candidate, zones, protected, left, right):
					cell = candidate
					break
		if cell.x < 0:
			continue
		_neutral_tower_cells[cell] = true
		var tower: Node2D = TOWER_SCENE.instantiate()
		tower.set("team", -1)
		tower.position = _cell_world(cell)
		tower.set_meta("map_neutral_tower", true)
		# 挂在地图根节点下才能和草丛/单位一起按 Y 排序
		get_parent().call_deferred("add_child", tower)


func _place_castles(left: Vector2i, right: Vector2i) -> void:
	var tower: Node2D = TOWER_SCENE.instantiate()
	tower.position = _cell_world(left)
	tower.set_meta("player_home", true)
	_tower_root.call_deferred("add_child", tower)

	var castle: Node2D = ENEMY_CASTLE_SCENE.instantiate()
	castle.position = _cell_world(right)
	castle.set_meta("enemy_home", true)
	get_parent().call_deferred("add_child", castle)


func _cell_world(cell: Vector2i) -> Vector2:
	return _ground.to_global(_ground.map_to_local(cell))


# ---------- 导航与碰撞 ----------

## 给寻路和碰撞用：哪些格是高台、哪些是楼梯、楼梯上下连接、哪些是墙
## 寻路构建前先等地图生成/烘焙导航就绪
func is_ready_for_nav() -> bool:
	if not generate_on_start:
		return true
	return not _cells.is_empty()


func get_nav_data() -> Dictionary:
	if not _baked_nav.is_empty():
		return _baked_nav
	var walls := {}
	for y in map_height:
		for x in map_width:
			var cell := Vector2i(x, y)
			if _is_wall_cell(cell):
				walls[cell] = true
	for cell in _stone_cells:
		walls[cell] = true
	for cell in _water_stone_cells:
		walls[cell] = true
	# 金矿不阻挡移动，只作为挖矿点；矿工站旁边挖
	var low_stones := _stone_cells.duplicate()
	for cell in _water_stone_cells:
		low_stones[cell] = true
	return {
		"plateau": _plateau_cells,
		"stairs": _stair_cells,
		"stair_links": _stair_links,
		"stair_diagonals": _stair_diagonals,
		"walls": walls,
		"stones": low_stones,
		"mines": _mine_cells,
		"water": _water_cells,
	}


func _is_wall_cell(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.x >= map_width or cell.y < 0 or cell.y >= map_height:
		return false
	return int(_cells[cell.y][cell.x]) == Kind.WALL \
		and not _plateau_cells.has(cell) and not _stair_cells.has(cell)


## 所有地形碰撞都画进一张 TileMapLayer：
## 0~15 号瓦片按“上/右/下/左”组合放高台边缘薄条，16 号瓦片是整格障碍。
## 金矿不在碰撞里，单位可以像穿过草丛一样从矿堆前后走过。
func _make_collision_tileset() -> TileSet:
	var tile_size: Vector2i = _ground.tile_set.tile_size
	var ts := TileSet.new()
	ts.tile_size = tile_size
	ts.add_physics_layer()
	ts.set_physics_layer_collision_layer(0, 1)
	ts.set_physics_layer_collision_mask(0, 0)

	var img := Image.create(17 * tile_size.x, tile_size.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var src := TileSetAtlasSource.new()
	src.texture = ImageTexture.create_from_image(img)
	src.texture_region_size = tile_size
	for i in 17:
		src.create_tile(Vector2i(i, 0))
	# 先挂进 TileSet，图块数据才会同步物理层数量
	ts.add_source(src)

	var hx := float(tile_size.x) * 0.5
	var hy := float(tile_size.y) * 0.5
	var edge := COLLISION_THICKNESS
	var sides := [
		[1, Rect2(-hx, -hy, tile_size.x, edge)],
		[2, Rect2(hx - edge, -hy, edge, tile_size.y)],
		[4, Rect2(-hx, hy - edge, tile_size.x, edge)],
		[8, Rect2(-hx, -hy, edge, tile_size.y)],
	]
	for mask in 16:
		var td := src.get_tile_data(Vector2i(mask, 0), 0)
		for side in sides:
			if (mask & int(side[0])) == 0:
				continue
			var r: Rect2 = side[1]
			td.add_collision_polygon(0)
			var idx := td.get_collision_polygons_count(0) - 1
			td.set_collision_polygon_points(0, idx, PackedVector2Array([
				r.position, Vector2(r.end.x, r.position.y),
				r.end, Vector2(r.position.x, r.end.y)]))

	var full := src.get_tile_data(Vector2i(16, 0), 0)
	full.add_collision_polygon(0)
	full.set_collision_polygon_points(0, 0, PackedVector2Array([
		Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(hx, hy), Vector2(-hx, hy)]))
	return ts


func _build_collision() -> void:
	var layer := TileMapLayer.new()
	layer.name = "collision"
	layer.tile_set = _make_collision_tileset()
	layer.z_index = -3
	get_parent().call_deferred("add_child", layer)

	var full := Vector2i(16, 0)
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	var bits := [1, 2, 4, 8]
	# 高台外沿：相邻不是高台、不是楼梯口、也不是岩壁的方向铺薄碰撞条
	for cell in _plateau_cells:
		var mask := 0
		for i in dirs.size():
			var n: Vector2i = cell + dirs[i]
			if _plateau_cells.has(n):
				continue
			if _stair_links.has(cell) and _stair_links[cell] == n:
				continue
			if _stair_open_edges.has(cell) and _stair_open_edges[cell] == n:
				continue
			if _is_wall_cell(n):
				continue
			mask |= int(bits[i])
		if mask != 0:
			layer.set_cell(cell, 0, Vector2i(mask, 0))

	for y in map_height:
		for x in map_width:
			var cell := Vector2i(x, y)
			if _is_wall_cell(cell):
				layer.set_cell(cell, 0, full)

	# 石头整格阻挡；金矿不在这里，保持可通行
	for cell in _stone_cells:
		layer.set_cell(cell, 0, full)
	for cell in _water_stone_cells:
		layer.set_cell(cell, 0, full)
