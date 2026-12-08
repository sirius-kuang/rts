extends "res://handpainted/building.gd"
const UnitTypes = preload("res://handpainted/unit_types.gd")

## 敌方塔：三种状态
##   DORMANT  休眠：什么都不做
##   GARRISON 驻守：按 garrison_plan 攒兵，被打才放出来
##   RAIDER   突袭：先驻守 1 个剑士，之后每隔 raid_interval 派兵打我方塔

enum Mode { DORMANT, GARRISON, RAIDER }

@export var mode := Mode.DORMANT
## 主塔：被打会让所有敌方塔激活
@export var is_main := false
@export var train_interval := 3.0
@export var raid_interval := 8.0
## 常驻守家单位数（派兵时不会把它们派出去）
@export var keep_garrison := 1
## 驻军攒到这个数量才开始往外派兵
@export var raid_ready_count := 2
## 激活后隔多少秒才派出第一波（由 EnemyDirector 按距离顺序赋值）
@export var first_raid_delay := 0.0
## 出兵速度倍率：1.0 = 正常，2.0 = 出兵间隔减半
@export var raid_speed_scale := 1.0
## 每次派出去的兵种。主塔配成剑士 + 弓箭手小队
@export var raid_squad: Array[String] = ["sword"]
## 这一批突袭兵全部阵亡后，隔多少秒才补下一批
@export var respawn_delay := 15.0
## 打开后会在输出面板打印每座塔的驻军/派兵决策
@export var debug_raid := false
@export var entrance_offset := Vector2(0, 160)
@export var walk_out_distance := 100.0
@export var walk_out_spread := 60.0
## 驻守编制（按顺序补兵）
@export var garrison_plan: Array[String] = ["sword", "sword", "archer"]
@export var raid_scene: PackedScene = preload("res://handpainted/warrior.tscn")
## 占领后替换成的玩家建筑场景
@export var captured_scene: PackedScene
## 占领后换的贴图（可选）
@export var blue_texture: Texture2D

const SWORD_ICON := preload("res://graphics/ui/sword_icon.png")
const ICON_GAP := 34.0
const ICON_SCALE := 0.10

@onready var _icons: Node2D = get_node_or_null("Icons")

var _garrison: Array[Node2D] = []
## 当前在外面打的那一批（塔里只保留 keep_garrison 个守军）
var _raiders: Array[Node2D] = []
var _train_timer := 0.0
var _raid_timer := 0.0
## 首波倒计时：>0 时只训练守军，不派兵
var _first_raid_timer := 0.0
var _alerted := false


func _on_ready() -> void:
	add_to_group("enemy_tower")
	_rebuild_icons()


## 驻军数量用小剑图标显示在塔顶（只显示，不可点）
func _rebuild_icons() -> void:
	if _icons == null:
		return
	for c in _icons.get_children():
		_icons.remove_child(c)
		c.queue_free()
	var n := _garrison.size()
	for i in n:
		var s := Sprite2D.new()
		s.texture = SWORD_ICON
		s.modulate = Color(1.0, 0.55, 0.55)
		s.scale = Vector2.ONE * ICON_SCALE
		s.position = Vector2((i - (n - 1) * 0.5) * ICON_GAP, 0.0)
		_icons.add_child(s)
	_sync_icon_scale()


## 图标是屏幕级 UI：用 1/zoom 抵消相机缩放
func _sync_icon_scale() -> void:
	if _icons == null:
		return
	var cam := get_viewport().get_camera_2d()
	if cam != null and cam.zoom.x > 0.0:
		_icons.scale = Vector2.ONE / cam.zoom.x


func _process(delta: float) -> void:
	super._process(delta)
	_sync_icon_scale()
	if is_depleted() or mode == Mode.DORMANT:
		return
	if mode == Mode.GARRISON:
		_tick_garrison(delta)
	else:
		_tick_raider(delta)


func _debug_log(msg: String) -> void:
	if debug_raid:
		print("[", name, "] ", msg)


func set_mode(new_mode: int) -> void:
	if is_depleted():
		return
	mode = new_mode
	_train_timer = 0.0
	# 每座塔随机错开一下，避免所有塔同一秒出兵
	_raid_timer = randf_range(0.0, raid_interval)
	_first_raid_timer = first_raid_delay if new_mode == Mode.RAIDER else 0.0


func get_entrance_position() -> Vector2:
	return global_position + entrance_offset


# ---------- 训练 ----------

func _tick_garrison(delta: float) -> void:
	if _garrison.size() >= garrison_plan.size():
		return
	_train_timer -= delta
	if _train_timer > 0.0:
		return
	_train_timer = train_interval
	_train(garrison_plan[_garrison.size()], false)


func _tick_raider(delta: float) -> void:
	# 家里始终只保留 keep_garrison 个守军
	if _garrison.size() < keep_garrison:
		_train_timer -= delta
		if _train_timer <= 0.0:
			_train_timer = train_interval
			_train("sword", false)
			_debug_log("train home guard -> %d" % _garrison.size())
		return

	# 首波时间没到：只练守军，不派兵
	if _first_raid_timer > 0.0:
		_first_raid_timer -= delta
		if _first_raid_timer <= 0.0:
			_train_timer = 0.0          # 时间一到立刻出兵
			_debug_log("first raid unlocked")
		return

	# 小队还有人活着：不再派兵，等他们倒下
	if _any_raider_alive():
		return

	_raiders.clear()

	_train_timer -= delta
	if _train_timer <= 0.0:
		_train_timer = respawn_delay / maxf(raid_speed_scale, 0.1)
		_debug_log("send squad x%d" % raid_squad.size())
		_send_squad()


## 外面还有活着的突袭兵吗
func _any_raider_alive() -> bool:
	for u in _raiders:
		if is_instance_valid(u) and u.is_inside_tree():
			return true
	return false


## 一次性派出一整个小队
func _send_squad() -> void:
	for t in raid_squad:
		_train(t, true)


func _train(unit_type: String, as_raider: bool) -> void:
	var scene: PackedScene = raid_scene
	if UnitTypes.SCENES.has(unit_type):
		scene = UnitTypes.SCENES[unit_type]
	if scene == null:
		return

	var unit: Node2D = scene.instantiate()
	unit.set("team", team)
	unit.modulate = Color(1.0, 0.5, 0.5, 1.0)
	get_parent().add_child(unit)
	unit.global_position = get_entrance_position()

	if as_raider:
		_raiders.append(unit)
		var target := _nearest_player_tower()
		if unit.has_method("set_objective") and target != null:
			unit.set_objective(target)
			unit.move_to(target.global_position)
		return

	# 驻守：藏进塔里
	unit.visible = false
	unit.set_physics_process(false)
	unit.remove_from_group("units")
	unit.remove_from_group("selectable")
	_garrison.append(unit)
	_rebuild_icons()


# ---------- 受击 / 占领 ----------

func _on_damaged() -> void:
	# 睡眠的塔被打了就自己激活，不能白挨打
	if mode == Mode.DORMANT:
		set_mode(Mode.RAIDER)
	_release_garrison()
	if is_main and not _alerted:
		_alerted = true
		var d := get_tree().get_first_node_in_group("enemy_director")
		if d != null and d.has_method("on_main_attacked"):
			d.on_main_attacked()


## 从驻军里抽一个派出去（至少留 keep_garrison 个）
func _send_raider_from_garrison() -> void:
	if _garrison.size() <= keep_garrison:
		return
	var unit: Node2D = _garrison.pop_front()
	if unit == null or not is_instance_valid(unit):
		return
	_raiders.append(unit)
	_deploy(unit)
	_rebuild_icons()


## 把一个驻军单位放到门口并派出去打最近的玩家塔
func _deploy(unit: Node2D) -> void:
	unit.global_position = get_entrance_position()
	unit.visible = true
	unit.set_physics_process(true)
	unit.add_to_group("units")
	var target := _nearest_player_tower()
	if target == null:
		return
	if unit.has_method("set_objective"):
		unit.set_objective(target)
	if unit.has_method("move_to"):
		unit.move_to(target.global_position)


func _release_garrison() -> void:
	if _garrison.is_empty():
		return
	var units := _garrison.duplicate()
	_garrison.clear()
	_raiders.clear()
	_rebuild_icons()
	for unit in units:
		if is_instance_valid(unit):
			_deploy(unit)


func _on_captured() -> void:
	_garrison.clear()
	var d := get_tree().get_first_node_in_group("enemy_director")
	if d != null and d.has_method("on_tower_captured"):
		d.on_tower_captured(self)

	# exit all groups before swap
	remove_from_group("enemy_tower")
	remove_from_group("units")
	remove_from_group("blocking_building")
	remove_from_group("capturable")

	# 这座塔变成我方的了，寻路要重新算障碍
	var pf := get_tree().get_first_node_in_group("pathfinder")
	if pf != null and pf.has_method("rebuild"):
		pf.rebuild()

	var scene: PackedScene = captured_scene
	if scene == null:
		scene = load("res://handpainted/tower.tscn")
	var tower: Node2D = scene.instantiate()
	tower.global_position = global_position
	get_parent().add_child(tower)
	call_deferred("queue_free")

func _nearest_player_tower() -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	for t in get_tree().get_nodes_in_group("player_tower"):
		if not (t is Node2D):
			continue
		var d := global_position.distance_to((t as Node2D).global_position)
		if d < best_dist:
			best_dist = d
			best = t as Node2D
	return best
