extends StaticBody2D
## 塔：检测范围内的单位，并容纳它们。

signal unit_stored(unit: Node2D, count: int)
signal unit_released(unit: Node2D, count: int)

@export var capacity := 3
@export var detect_radius := 130.0

var units: Array[Node2D] = []

var _area: Area2D


func _ready() -> void:
	add_to_group("garrisonable")
	_area = Area2D.new()
	_area.collision_layer = 0
	_area.collision_mask = 4          # 只认 player 层
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = detect_radius
	cs.shape = circle
	_area.add_child(cs)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)


func is_full() -> bool:
	return units.size() >= capacity


func count() -> int:
	return units.size()


## 容纳：隐藏 + 停止物理 + 移出可选组
func store(unit: Node2D) -> bool:
	if unit == null or not is_instance_valid(unit):
		return false
	if units.has(unit) or is_full():
		return false
	unit.is_selected = false
	units.append(unit)
	unit.velocity = Vector2.ZERO
	unit.visible = false
	unit.set_physics_process(false)
	unit.remove_from_group("selectable")

	unit_stored.emit(unit, units.size())
	return true


## 全部放出来，落在塔底
func release_all() -> void:
	if units.is_empty():
		return
	var base := global_position + Vector2(0, 120)
	for i in range(units.size() - 1, -1, -1):
		var u := units[i]
		units.remove_at(i)
		if not is_instance_valid(u):
			continue
		u.global_position = base + Vector2(randf_range(-20.0, 20.0), randf_range(0.0, 20.0))
		u.velocity = Vector2.ZERO
		u.visible = true
		u.set_physics_process(true)
		u.add_to_group("selectable")
		unit_released.emit(u, units.size())


func _on_body_entered(body: Node2D) -> void:
	if is_full() or not body.is_in_group("selectable"):
		return
	store(body)
