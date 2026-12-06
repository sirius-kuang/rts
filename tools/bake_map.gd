extends Node
## 把 map.tscn 的程序生成结果烘焙成场景里的 TileMapLayer 瓦片：
## 地形层、高台、装饰、塔、城堡、碰撞体全部写进场景，导航数据存 map_nav.json。
## 烘焙后 MapGenerator 只读取 baked_nav_path，不再重新随机生成。
##
## 用法（项目目录下）：
##   Godot.exe --headless --path . res://tools/bake_map.tscn
##
## 改 BAKE_SEED 可以重新随机一张图后再烘焙；重复运行会按同一种子稳定重建。
## 第一次运行会导出楼梯蒙版 PNG 并提示；等编辑器导入该 PNG 后再运行一次完成烘焙。

const MAP_SCENE := "res://map.tscn"
const TILESET_PATH := "res://graphics/Tileset/map_tileset.tres"
const NAV_PATH := "res://map_nav.json"
const STAIR_MASK_PATH := "res://graphics/Tileset/tilemap_stair_mask.png"
const BAKE_SEED := 20261206
const KEEP_CHILDREN := ["MapGenerator", "PathFinder", "ground", "Camera2D", "tower_in", "ui"]
const GENERATED_CHILDREN := ["terrain_base", "walls", "plateau_foreground",
	"decorations", "plateau_collision", "EnemyCastle"]

var _base: Node2D
var _run: Node2D


func _ready() -> void:
	_run_bake.call_deferred()


func _run_bake() -> void:
	var packed: PackedScene = load(MAP_SCENE)
	if packed == null:
		_fail("无法加载 " + MAP_SCENE)
		return
	var seed := _bake_seed()
	# base 不进场景树，保留干净的 UI；run 进树跑一遍生成器
	_base = packed.instantiate()
	_run = packed.instantiate()
	var run_gen: Node = _run.get_node("MapGenerator")
	# 已烘焙过的场景也能重新生成：清掉旧世界节点和运行时追加的 TileSet 源
	run_gen.generate_on_start = true
	run_gen.rng_seed = seed
	_reset_extra_sources(_run.get_node("ground").tile_set)
	_strip_world(_base)
	get_tree().root.add_child(_run)
	get_tree().current_scene = _run
	for i in 5:
		await get_tree().process_frame

	var gen: Node = _run.get_node("MapGenerator")
	if not gen.get("_masked_stair_cells").is_empty() \
			and not FileAccess.file_exists(STAIR_MASK_PATH):
		if gen.save_stair_mask_png(STAIR_MASK_PATH):
			print("BakeMap: 已导出 ", STAIR_MASK_PATH, "，请让编辑器导入后重新运行烘焙")
		else:
			print("BakeMap: 楼梯蒙版导出失败")
		get_tree().quit(0)
		return

	var run_ground: TileMapLayer = _run.get_node("ground")
	var tileset: TileSet = run_ground.tile_set
	if ResourceSaver.save(tileset, TILESET_PATH) != OK:
		_fail("无法保存 TileSet " + TILESET_PATH)
		return
	var saved_tileset: TileSet = load(TILESET_PATH)
	if saved_tileset == null:
		_fail("无法重新加载 TileSet " + TILESET_PATH)
		return

	# 生成出来的世界节点搬到干净场景
	for child in _run.get_children():
		if String(child.name) in KEEP_CHILDREN:
			continue
		_run.remove_child(child)
		_base.add_child(child)
	var run_tower: Node2D = _run.get_node("tower_in")
	var base_tower: Node2D = _base.get_node("tower_in")
	for child in run_tower.get_children():
		run_tower.remove_child(child)
		base_tower.add_child(child)

	# 地面瓦片逐格复制，连同渲染用的 TileSet 一起进场景
	var base_ground: TileMapLayer = _base.get_node("ground")
	for cell in run_ground.get_used_cells():
		base_ground.set_cell(cell,
			run_ground.get_cell_source_id(cell),
			run_ground.get_cell_atlas_coords(cell),
			run_ground.get_cell_alternative_tile(cell))
	_base.y_sort_enabled = _run.y_sort_enabled
	_assign_tileset(_base, saved_tileset)

	gen.save_baked_nav(NAV_PATH)
	var base_gen: Node = _base.get_node("MapGenerator")
	base_gen.generate_on_start = false
	base_gen.baked_nav_path = NAV_PATH
	base_gen.rng_seed = seed
	base_gen.map_width = int(gen.get("map_width"))
	base_gen.map_height = int(gen.get("map_height"))
	# 塔、城堡是子场景实例，只给实例根设 owner，内部节点仍归子场景
	for child in _base.get_children():
		_set_owner(child, _base)

	var out := PackedScene.new()
	if out.pack(_base) != OK:
		_fail("打包场景失败")
		return
	if ResourceSaver.save(out, MAP_SCENE) != OK:
		_fail("保存场景失败 " + MAP_SCENE)
		return
	print("BakeMap: 完成 -> ", MAP_SCENE, " / ", TILESET_PATH, " / ", NAV_PATH)
	get_tree().quit(0)


## 去掉上一次烘焙追加的图集源，只保留原图集 source 0
func _reset_extra_sources(tileset: TileSet) -> void:
	if tileset == null:
		return
	for i in range(tileset.get_source_count() - 1, 0, -1):
		var source_id := tileset.get_source_id(i)
		if source_id > 0:
			tileset.remove_source(source_id)


## 从干净场景里清掉已烘焙的世界节点，保证重新烘焙时不会叠两份
func _strip_world(root: Node) -> void:
	for child in root.get_children():
		var generated: bool = String(child.name) in GENERATED_CHILDREN \
			or child.has_meta("map_bush") \
			or (child is AnimatedSprite2D and child.is_in_group("bush"))
		if generated:
			root.remove_child(child)
			child.free()
	var ground := root.get_node_or_null("ground") as TileMapLayer
	if ground != null:
		ground.clear()
	var tower_in := root.get_node_or_null("tower_in")
	if tower_in != null:
		for child in tower_in.get_children():
			tower_in.remove_child(child)
			child.free()


func _bake_seed() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			return int(arg.trim_prefix("--seed="))
	return BAKE_SEED


func _assign_tileset(node: Node, tileset: TileSet) -> void:
	if node is TileMapLayer:
		node.tile_set = tileset
	for child in node.get_children():
		_assign_tileset(child, tileset)


func _set_owner(node: Node, root: Node) -> void:
	node.owner = root
	if node != root and not node.scene_file_path.is_empty():
		return
	for child in node.get_children():
		_set_owner(child, root)


func _fail(message: String) -> void:
	push_error("BakeMap: " + message)
	get_tree().quit(1)
