extends StaticBody2D
## 塔：容纳驻军、按兵种逐个放出单位，也可以生产新的士兵。
## 中立塔（team = -1）需要同阵营驻军达到 capture_units 才会归该阵营；
## 归属塔有血量，被拆掉后会变回中立，驻军可以维修。

signal unit_stored(unit: Node2D, count: int)
signal unit_released(unit: Node2D, count: int)
signal production_started(unit_type: String, duration: float)
signal production_progress(ratio: float)
signal production_finished(unit: Node2D, unit_type: String)
signal team_changed(team: int)

## 阵营：0 = 玩家，1 = 敌方，-1 = 中立
@export var team := 0
@export var max_hp := 2000.0
## 中立塔需要多少同阵营驻军才能占领
@export var capture_units := 3
## 归属塔每隔这么久产一次金币（秒）
@export var gold_interval := 90.0
@export var gold_min := 50
@export var gold_max := 150
## 近战与箭矢判定用的建筑半径（比塔身半宽大，保证近战贴边就能打到）
@export var hit_radius := 80.0

@export var capacity := 3
## 塔底入口相对塔原点的偏移（要能让碰撞圆完全避开塔身）
@export var entrance_offset := Vector2(0, 160)
## 出塔行走方向额外随机偏转（度），避免多个兵走成完全重合的直线
@export var release_angle_jitter_deg := 5.0

const RELEASE_INTERVAL := 0.7
const RELEASE_WALK_DIST := 90.0
const ICON_SCENE = preload("res://garrison_icon.tscn")
## 图标之间的间距。Icons 节点做了 1/zoom 缩放，所以这里的单位等于屏幕像素。
const ICON_GAP := 46.0
## 出塔后的落脚点横向错开，三个一组形成小堆，避免排成一条线互相顶
const WALK_SLOTS := [0.0, -52.0, 52.0]
## 塔被拆掉后残余的血量比例，重新占领后可以靠驻军修回来
const DESTROYED_HP_RATIO := 0.25

var units: Array[Node2D] = []
var hp := 0.0
var _gold_timer := 0.0

var _production_type := ""
var _produce_total := 0.0
var _produce_left := 0.0
var _production_queue: Array[String] = []

var _release_queue: Array[Node2D] = []
var _release_busy := false
var _release_timer := 0.0
var _walk_slot := 0

@onready var _icons: Node2D = $Icons
@onready var _sprite: Sprite2D = $Sprite2D
@onready var _health_bar = get_node_or_null("HealthBar")


func _ready() -> void:
	add_to_group("garrisonable")
	add_to_group("blocking_building")
	add_to_group("attackable_buildings")

	# 塔顶图标是屏幕级 UI：用 1/zoom 抵消相机缩放，图标才会保持恒定大小
	var cam := get_viewport().get_camera_2d()
	if cam != null and cam.zoom.x > 0.0:
		_icons.scale = Vector2.ONE / cam.zoom.x

	hp = max_hp
	_gold_timer = gold_interval * randf_range(0.7, 1.0)
	_apply_team_visual()
	_update_health_bar()
	_rebuild_icons()


func is_neutral() -> bool:
	return team < 0


func get_hit_radius() -> float:
	return hit_radius


## 中立塔是否还能被该阵营占领（塔里没有别的阵营的兵）
func can_be_captured_by(team_id: int) -> bool:
	if team >= 0:
		return false
	for unit in units:
		if is_instance_valid(unit):
			return _unit_team(unit) == team_id
	return true


## 驻军里同阵营人数最多的数量，用于中立塔的占领进度显示
func capture_progress() -> int:
	var counts := {}
	var best := 0
	for unit in units:
		if not is_instance_valid(unit):
			continue
		var t := _unit_team(unit)
		if t < 0:
			continue
		var n := int(counts.get(t, 0)) + 1
		counts[t] = n
		best = maxi(best, n)
	return best


func _unit_team(unit: Node) -> int:
	var t = unit.get("team")
	return -1 if t == null else int(t)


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
	# 已经归属的塔只能收留自己阵营的兵；中立塔一次只接纳一个阵营
	if team >= 0 and _unit_team(unit) != team:
		return false
	if team < 0 and not units.is_empty() and _unit_team(units[0]) != _unit_team(unit):
		return false
	if unit.has_meta("capture_tower"):
		unit.remove_meta("capture_tower")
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

	_check_capture()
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
	# 只有玩家阵营的兵才能被框选，敌方塔楼被拆后放出来的兵不能给玩家操作
	if _unit_team(unit) == 0:
		unit.add_to_group("selectable")
	unit.set_deferred("collision_layer", int(unit.get_meta("stored_layer", 4)))
	unit.set_deferred("collision_mask", int(unit.get_meta("stored_mask", 7)))
	unit.remove_meta("stored_layer")
	unit.remove_meta("stored_mask")
	unit_released.emit(unit, units.size())
	_rebuild_icons()
	return unit


# ---------- 阵营、占领与血量 ----------

## 中立塔的驻军里某个阵营达到 capture_units 就归该阵营
func _check_capture() -> void:
	if team >= 0:
		return
	var counts := {}
	for unit in units:
		if not is_instance_valid(unit):
			continue
		var t := _unit_team(unit)
		if t < 0:
			continue
		counts[t] = int(counts.get(t, 0)) + 1
	for t in counts:
		if int(counts[t]) >= capture_units:
			_set_team(int(t))
			return


func _set_team(new_team: int) -> void:
	if team == new_team:
		return
	# 先按原阵营退款，再改阵营；易主后不能再接着造对面阵营的兵
	if _production_type != "" or not _production_queue.is_empty():
		_cancel_production()
	team = new_team
	_apply_team_visual()
	if new_team >= 0:
		# 被占领时把其他阵营的驻军请出去
		_eject_other_teams(new_team)
		_gold_timer = gold_interval * randf_range(0.7, 1.0)
	_update_health_bar()
	team_changed.emit(team)


func _eject_other_teams(owner_team: int) -> void:
	for unit in units.duplicate():
		if not is_instance_valid(unit) or _unit_team(unit) == owner_team:
			continue
		if not _release_queue.has(unit):
			_release_queue.append(unit)
	_begin_release()


func _apply_team_visual() -> void:
	if _sprite != null:
		if team < 0:
			_sprite.modulate = Color(0.72, 0.74, 0.72, 1.0)
		elif team == 0:
			_sprite.modulate = Color.WHITE
		else:
			_sprite.modulate = Color(1.0, 0.55, 0.55, 1.0)


func _update_health_bar() -> void:
	if _health_bar == null:
		return
	_health_bar.set_health(hp, max_hp)
	_health_bar.visible = team >= 0


func take_damage(amount: float) -> void:
	if team < 0 or amount <= 0.0:
		return
	hp -= amount
	_update_health_bar()
	if hp <= 0.0:
		_on_destroyed()


func _on_destroyed() -> void:
	_cancel_production()
	release_all()
	_set_team(-1)
	hp = max_hp * DESTROYED_HP_RATIO
	_update_health_bar()


func _cancel_production() -> void:
	if _production_type != "":
		_refund(_production_type)
		_production_type = ""
		_produce_left = 0.0
	for t in _production_queue:
		_refund(t)
	_production_queue.clear()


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
		_icons.add_child(icon)
		icon.unit = units[i]
		icon.position = Vector2((i - (n - 1) * 0.5) * ICON_GAP, 0.0)


func is_producing() -> bool:
	return _production_type != ""


func production_ratio() -> float:
	if _production_type == "" or _produce_total <= 0.0:
		return 0.0
	return clampf(1.0 - _produce_left / _produce_total, 0.0, 1.0)


func can_produce(unit_type: String) -> bool:
	if team != 0 or not UnitTypes.SCENES.has(unit_type):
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


## AI 专用生产：直接花本阵营的钱，不排队
func ai_start_production(unit_type: String) -> bool:
	if team < 0 or is_producing() or not UnitTypes.SCENES.has(unit_type):
		return false
	var cost: int = int(UnitTypes.COSTS.get(unit_type, 0))
	if cost > 0 and not Economy.spend_team(team, cost):
		return false
	_begin_unit(unit_type)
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
	if _production_type != "":
		_produce_left -= delta
		production_progress.emit(production_ratio())
		if _produce_left <= 0.0:
			_finish_production()

	if _release_busy:
		_update_release(delta)

	_update_gold(delta)
	_update_repair(delta)


## 归属塔定期产金币；中立塔不产
func _update_gold(delta: float) -> void:
	if team < 0:
		return
	_gold_timer -= delta
	if _gold_timer > 0.0:
		return
	_gold_timer = gold_interval
	var lo := mini(gold_min, gold_max)
	var hi := maxi(gold_min, gold_max)
	var amount := randi_range(lo, hi)
	var economy := get_tree().get_first_node_in_group("economy")
	if economy == null:
		return
	if economy.has_method("add_gold_team"):
		economy.add_gold_team(team, amount)
	elif economy.has_method("add_gold"):
		economy.add_gold(amount)


## 驻军维修：每分钟回复量等于驻军总价
func _update_repair(delta: float) -> void:
	if hp >= max_hp or units.is_empty():
		return
	var total_cost := 0
	for unit in units:
		if is_instance_valid(unit):
			total_cost += int(UnitTypes.COSTS.get(unit_type_of(unit), 0))
	if total_cost <= 0:
		return
	hp = minf(max_hp, hp + float(total_cost) / 60.0 * delta)
	_update_health_bar()


func _finish_production() -> void:
	var unit_type := _production_type
	_production_type = ""
	var scene: PackedScene = UnitTypes.SCENES[unit_type]
	var unit: Node2D = scene.instantiate()
	unit.set("team", team)
	if team != 0:
		unit.modulate = Color(1.0, 0.5, 0.5, 1.0)
	# 直接挂到地图根节点，和草丛/其他单位一起参与 Y 排序
	get_tree().current_scene.add_child(unit)
	unit.global_position = get_entrance_position()
	unit.set_meta("unit_type", unit_type)
	unit.walk_out(_next_walk_target())
	production_finished.emit(unit, unit_type)
	_start_next()
