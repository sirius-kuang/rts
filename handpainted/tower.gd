extends StaticBody2D
const UnitTypes = preload("res://handpainted/unit_types.gd")
## 塔：容纳驻军、按兵种逐个放出单位，也可以生产新的士兵。

signal unit_stored(unit: Node2D, count: int)
signal unit_released(unit: Node2D, count: int)
signal production_started(unit_type: String, duration: float)
signal production_progress(ratio: float)
signal production_finished(unit: Node2D, unit_type: String)
## 阵营变化（无主 / 被我方占 / 被敌方占），状态面板用它刷新
signal team_changed(team: int)

@export var capacity := 3
## 建筑所属阵营：0 = 玩家，1 = 敌人。敌人靠这个判断要不要打它。
@export var team := 0
@export var max_hp := 600.0
## 这座塔每秒产出多少金币（进入所属阵营的账户）
@export var gold_per_second := 5.0

var hp := 0.0
## 这座塔在 Economy 里的收入登记键
var _income_key := ""

@onready var _health_bar = get_node_or_null("HealthBar")

## 血量归零后进入无主状态，等任意一方来占领
var _depleted := false
var _capture_progress := 0.0
## 正在占领的单位数（给状态面板显示用）
var capture_units := 1
## 占领判定半径（像素）
@export var capture_radius := 150.0
## 占领所需秒数
@export var capture_time := 5.0
## 塔满时产出的单位先在门口待命，等有空位再进塔
var _pending_unit: Node2D = null
## 塔底入口相对塔原点的偏移（要能让碰撞圆完全避开塔身）
@export var entrance_offset := Vector2(0, 160)
## 出塔行走方向额外随机偏转（度），避免多个兵走成完全重合的直线
@export var release_angle_jitter_deg := 5.0

const RELEASE_INTERVAL := 0.7
const RELEASE_WALK_DIST := 90.0
const ICON_SCENE = preload("res://handpainted/garrison_icon.tscn")
## 驻军头像按兵种区分（从各单位 Idle 贴图切的第一帧）
const PORTRAIT_SWORD := preload("res://graphics/ui/portrait_sword.png")
const PORTRAIT_ARCHER := preload("res://graphics/ui/portrait_archer.png")
const PORTRAIT_MINER := preload("res://graphics/ui/portrait_miner.png")
## 图标之间的间距。Icons 节点做了 1/zoom 缩放，所以这里的单位等于屏幕像素。
const ICON_GAP := 46.0
## 出塔后的落脚点横向错开，三个一组形成小堆，避免排成一条线互相顶
const WALK_SLOTS := [0.0, -52.0, 52.0]

var units: Array[Node2D] = []

var _production_type := ""
var _produce_total := 0.0
var _produce_left := 0.0
var _production_queue: Array[String] = []

var _release_queue: Array[Node2D] = []
var _release_busy := false
var _release_timer := 0.0
var _walk_slot := 0

@onready var _icons: Node2D = $Icons


func _ready() -> void:
	add_to_group("garrisonable")
	add_to_group("blocking_building")
	# 加入 units 组，敌方单位才会把它当攻击目标
	add_to_group("units")
	add_to_group("player_tower")
	hp = max_hp

	# 塔持续产出金币
	_income_key = "tower_%d" % get_instance_id()
	Economy.set_income(team, _income_key, gold_per_second)

	# 塔顶图标是屏幕级 UI：用 1/zoom 抵消相机缩放，图标才会保持恒定大小
	var cam := get_viewport().get_camera_2d()
	if cam != null and cam.zoom.x > 0.0:
		_icons.scale = Vector2.ONE / cam.zoom.x

	_rebuild_icons()


## 受到攻击：把驻军全部放出来迎击
func take_damage(amount: float) -> void:
	if _depleted or hp <= 0.0:
		return
	hp -= amount
	_update_health_bar()
	release_all()
	if hp <= 0.0:
		_become_neutral()


func _update_health_bar() -> void:
	if _health_bar != null:
		_health_bar.set_health(hp, max_hp)


## 血量归零：不摧毁，变成无主塔，等任意一方来占领
func _become_neutral() -> void:
	hp = 0.0
	_depleted = true
	_capture_progress = 0.0
	Economy.clear_income(team, _income_key)
	team = -1
	team_changed.emit(team)
	remove_from_group("player_tower")
	remove_from_group("units")
	remove_from_group("garrisonable")
	release_all()
	if _health_bar != null:
		_health_bar.set_ratio(0.0)


## 是否处于无主状态（状态面板按这个决定显示血量还是占领进度）
func is_neutral() -> bool:
	return _depleted


## 无主且血量已归零
func is_broken() -> bool:
	return _depleted


## 占领进度 0~1
func capture_progress() -> float:
	return _capture_progress


## 无主状态下推进占领进度（没人占时暂停，不回退）
func _tick_capture(delta: float) -> void:
	var who := _capturing_team()
	if who < 0:
		return
	_capture_progress = minf(_capture_progress + delta / maxf(capture_time, 0.1), 1.0)
	if _health_bar != null:
		_health_bar.set_ratio(_capture_progress)
	if _capture_progress >= 1.0:
		_complete_capture(who)


## 范围内正在占领的单位属于哪个阵营；没人返回 -1
func _capturing_team() -> int:
	for u in get_tree().get_nodes_in_group("units"):
		if not (u is Node2D):
			continue
		if u.is_in_group("blocking_building"):
			continue
		var t = u.get("team")
		if t == null:
			continue
		var ti := int(t)
		if ti < 0:
			continue
		if global_position.distance_to((u as Node2D).global_position) <= capture_radius:
			return ti
	return -1


## 占领完成：who == 0 变回我方塔，否则替换成敌方塔
func _complete_capture(who: int) -> void:
	_depleted = false
	_capture_progress = 0.0
	hp = max_hp
	team = who
	team_changed.emit(team)
	add_to_group("units")
	add_to_group("garrisonable")
	_update_health_bar()

	if who == 0:
		add_to_group("player_tower")
		_income_key = "tower_%d" % get_instance_id()
		Economy.set_income(0, _income_key, gold_per_second)
		_rebuild_icons()
	else:
		var scene: PackedScene = load("res://handpainted/enemy_castle.tscn")
		if scene != null:
			var enemy: Node2D = scene.instantiate()
			enemy.global_position = global_position
			get_parent().add_child(enemy)

	var pf := get_tree().get_first_node_in_group("pathfinder")
	if pf != null and pf.has_method("rebuild"):
		pf.rebuild()

	if who != 0:
		call_deferred("queue_free")


func is_full() -> bool:
	return units.size() >= capacity


func count() -> int:
	return units.size()


func get_entrance_position() -> Vector2:
	return global_position + entrance_offset


## 轮换三个错开的出塔落脚点，让连续放出的单位堆在一起而不是排成直线
func _next_walk_target() -> Vector2:
	var dx: float = WALK_SLOTS[_walk_slot % WALK_SLOTS.size()]
	_walk_slot = (_walk_slot + 1) % WALK_SLOTS.size()
	var offset := Vector2(dx, RELEASE_WALK_DIST)
	if release_angle_jitter_deg > 0.0:
		var angle := deg_to_rad(randf_range(-release_angle_jitter_deg, release_angle_jitter_deg))
		offset = offset.rotated(angle)
	return get_entrance_position() + offset


# ---------- 驻军 ----------

## 容纳：隐藏 + 停止物理 + 移出可选组
func store(unit: Node2D) -> bool:
	if unit == null or not is_instance_valid(unit):
		return false
	if units.has(unit) or is_full():
		return false
	if unit.has_method("stop_orders"):
		unit.stop_orders()
	unit.is_selected = false
	units.append(unit)
	unit.visible = false
	unit.set_physics_process(false)
	unit.set_deferred("freeze", true)
	unit.remove_from_group("units")
	unit.remove_from_group("selectable")
	unit.set_meta("stored_layer", unit.get("collision_layer"))
	unit.set_meta("stored_mask", unit.get("collision_mask"))
	unit.set_deferred("collision_layer", 0)
	unit.set_deferred("collision_mask", 0)

	unit_stored.emit(unit, units.size())
	_rebuild_icons()
	return true


## 放出指定单位（供塔顶图标点击使用）。
## 只负责把单位从"被收容"状态恢复到场上的门口，之后由调用方自己下 walk_out/move_to。
func release(unit: Node2D) -> bool:
	var idx := units.find(unit)
	if idx < 0:
		return false
	return _release_one(idx) != null


func release_all() -> void:
	if units.is_empty():
		return
	for unit in units:
		if is_instance_valid(unit) and not _release_queue.has(unit):
			_release_queue.append(unit)
	_begin_release()


## 只放出某一兵种，返回排入出塔队列的数量
func release_type(unit_type: String) -> int:
	var added := 0
	for unit in units:
		if unit_type_of(unit) == unit_type and not _release_queue.has(unit):
			_release_queue.append(unit)
			added += 1
	if added > 0:
		_begin_release()
	return added


func unit_type_of(unit: Node2D) -> String:
	if unit == null or not is_instance_valid(unit):
		return ""
	var t = unit.get_meta("unit_type", null)
	if t == null:
		t = unit.get("unit_type")
	return "" if t == null else String(t)


func _begin_release() -> void:
	if _release_busy or _release_queue.is_empty():
		return
	_release_busy = true
	_release_timer = 0.0


func _update_release(delta: float) -> void:
	if _release_queue.is_empty():
		_release_busy = false
		return

	if _release_timer > 0.0:
		_release_timer -= delta
		return

	_release_next()


func _release_next() -> void:
	while not _release_queue.is_empty():
		var unit: Node2D = _release_queue.pop_front()
		if not is_instance_valid(unit):
			continue
		var index := units.find(unit)
		if index < 0:
			continue

		var released := _release_one(index)
		if released == null:
			continue

		released.walk_out(_next_walk_target())
		_release_timer = RELEASE_INTERVAL
		return
	_release_busy = false


func _release_one(index: int) -> Node2D:
	var unit := units[index]
	units.remove_at(index)
	if not is_instance_valid(unit):
		return null

	unit.global_position = get_entrance_position()
	if unit.has_method("stop_orders"):
		unit.stop_orders()
	unit.visible = true
	unit.set_physics_process(true)
	unit.set_deferred("freeze", false)
	unit.add_to_group("units")
	unit.add_to_group("selectable")
	unit.set_deferred("collision_layer", int(unit.get_meta("stored_layer", 4)))
	unit.set_deferred("collision_mask", int(unit.get_meta("stored_mask", 61)))
	unit.remove_meta("stored_layer")
	unit.remove_meta("stored_mask")
	unit_released.emit(unit, units.size())
	_rebuild_icons()
	return unit


# ---------- 生产 ----------

# ---------- 塔顶图标 ----------

func _rebuild_icons() -> void:
	if _icons == null:
		return

	for c in _icons.get_children():
		_icons.remove_child(c)
		c.queue_free()

	var n := units.size()
	for i in n:
		var icon = ICON_SCENE.instantiate()
		# 先给头像图再入树，图标自己会在 _ready 里适配成圆形
		if icon.has_method("set_portrait"):
			icon.set_portrait(_portrait_for(units[i]))
		_icons.add_child(icon)
		icon.unit = units[i]
		icon.position = Vector2((i - (n - 1) * 0.5) * ICON_GAP, 0.0)


## 按兵种挑驻军头像
func _portrait_for(unit: Node2D) -> Texture2D:
	match unit_type_of(unit):
		"archer":
			return PORTRAIT_ARCHER
		"miner":
			return PORTRAIT_MINER
		_:
			return PORTRAIT_SWORD


func is_producing() -> bool:
	return _production_type != ""


func production_ratio() -> float:
	if _production_type == "" or _produce_total <= 0.0:
		return 0.0
	return clampf(1.0 - _produce_left / _produce_total, 0.0, 1.0)


func can_produce(unit_type: String) -> bool:
	if not UnitTypes.SCENES.has(unit_type):
		return false
	var cost: int = int(UnitTypes.COSTS.get(unit_type, 0))
	return cost <= 0 or Economy.can_afford_team(team, cost)


## 点击生产按钮：立刻扣金币；空闲时立即开工，忙时排进队列
func start_production(unit_type: String) -> bool:
	if not can_produce(unit_type):
		return false
	var cost: int = int(UnitTypes.COSTS.get(unit_type, 0))
	if cost > 0 and not Economy.spend_team(team, cost):
		return false
	if _production_type == "":
		_begin_unit(unit_type)
	else:
		_production_queue.append(unit_type)
	return true


func _refund(unit_type: String) -> void:
	Economy.refund_team(team, int(UnitTypes.COSTS.get(unit_type, 0)))


## 当前生产中的同兵种 + 排队中的数量
func queue_count(unit_type: String) -> int:
	var n := 0
	if _production_type == unit_type:
		n += 1
	for t in _production_queue:
		if t == unit_type:
			n += 1
	return n


## 右上角减号：优先删排队中的最后一个，只有正在生产时才取消当前生产
func cancel_one(unit_type: String) -> bool:
	for i in range(_production_queue.size() - 1, -1, -1):
		if _production_queue[i] == unit_type:
			_production_queue.remove_at(i)
			_refund(unit_type)
			return true
	if _production_type == unit_type:
		_production_type = ""
		_produce_left = 0.0
		_refund(unit_type)
		_start_next()
		return true
	return false


func _begin_unit(unit_type: String) -> void:
	_production_type = unit_type
	_produce_total = float(UnitTypes.PRODUCE_TIMES.get(unit_type, 2.5))
	_produce_left = _produce_total
	production_started.emit(unit_type, _produce_total)


func _start_next() -> void:
	if _production_queue.is_empty():
		return
	_begin_unit(_production_queue.pop_front())


func _process(delta: float) -> void:
	# 无主状态：只推进占领进度
	if _depleted:
		_tick_capture(delta)
		return

	if _production_type != "":
		_produce_left -= delta
		production_progress.emit(production_ratio())
		if _produce_left <= 0.0:
			_finish_production()

	# 有空位就把待命的单位收进塔里
	if _pending_unit != null and is_instance_valid(_pending_unit) and not is_full():
		var parked := _pending_unit
		_pending_unit = null
		if store(parked):
			_start_next()

	if _release_busy:
		_update_release(delta)


func _finish_production() -> void:
	var unit_type := _production_type
	_production_type = ""
	var scene: PackedScene = UnitTypes.SCENES[unit_type]
	var unit: Node2D = scene.instantiate()
	# 直接挂到地图根节点，和草丛/其他单位一起参与 Y 排序
	get_tree().current_scene.add_child(unit)
	unit.global_position = get_entrance_position()
	unit.set_meta("unit_type", unit_type)
	if not store(unit):
		# 塔里满了：先让他在门口待命，不要踢到外面去
		unit.visible = false
		unit.set_physics_process(false)
		unit.freeze = true
		unit.remove_from_group("units")
		unit.remove_from_group("selectable")
		_pending_unit = unit
	production_finished.emit(unit, unit_type)
	if _pending_unit == null:
		_start_next()


## 身体半径：给攻击方计算射程用（碰撞盒较小边的一半）
func get_hit_radius() -> float:
	var cs := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs != null and cs.shape is RectangleShape2D:
		var s := (cs.shape as RectangleShape2D).size
		return minf(s.x, s.y) * 0.5
	return 0.0
