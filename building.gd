class_name Building
extends StaticBody2D
## 可被攻打的建筑基类：血量 / 受击 / 打空后待占领 / 我方单位站旁边按秒占领。

signal depleted
signal captured

@export var team := 1
@export var max_hp := 600.0
## 打空血后需要多少秒才能被我方占领
@export var capture_time := 5.0
## 占领判定半径
@export var capture_radius := 150.0

var hp := 0.0
var _depleted := false
var _captured := false
var _capture_progress := 0.0

@onready var _health_bar = get_node_or_null("HealthBar")
@onready var _sprite = get_node_or_null("Sprite2D")


func _ready() -> void:
	add_to_group("units")
	add_to_group("blocking_building")
	hp = max_hp
	_update_health_bar()
	_on_ready()


func _process(delta: float) -> void:
	if _depleted and not _captured:
		_tick_capture(delta)


# ---------- 子类挂钩 ----------

func _on_ready() -> void:
	pass


func _on_damaged() -> void:
	pass


func _on_captured() -> void:
	pass


# ---------- 血量 ----------

func take_damage(amount: float) -> void:
	if _depleted:
		return
	hp -= amount
	_update_health_bar()
	_on_damaged()
	if hp <= 0.0:
		_become_depleted()


func _become_depleted() -> void:
	hp = 0.0
	_depleted = true
	_capture_progress = 0.0
	_update_health_bar()
	add_to_group("capturable")
	_on_damaged()
	depleted.emit()


func _update_health_bar() -> void:
	if _health_bar != null:
		_health_bar.set_health(hp, max_hp)


## 身体半径：给攻击方计算射程用（碰撞盒较小边的一半）
func get_hit_radius() -> float:
	var cs := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs != null and cs.shape is RectangleShape2D:
		var s := (cs.shape as RectangleShape2D).size
		return minf(s.x, s.y) * 0.5
	return 0.0


func is_depleted() -> bool:
	return _depleted


func is_captured() -> bool:
	return _captured


# ---------- 占领 ----------

func _tick_capture(delta: float) -> void:
	if not _has_capturing_unit():
		return                          # 没人占：进度暂停，不回退
	_capture_progress = minf(_capture_progress + delta / maxf(capture_time, 0.1), 1.0)
	if _health_bar != null:
		_health_bar.set_ratio(_capture_progress)
	if _capture_progress >= 1.0:
		_captured = true
		remove_from_group("capturable")
		if _health_bar != null:
			_health_bar.hide()
		_on_captured()
		captured.emit()


func _has_capturing_unit() -> bool:
	for u in get_tree().get_nodes_in_group("units"):
		if not (u is Node2D):
			continue
		if u.is_in_group("blocking_building"):
			continue
		var t = u.get("team")
		if t == null or int(t) != 0:
			continue
		if global_position.distance_to((u as Node2D).global_position) <= capture_radius:
			return true
	return false
