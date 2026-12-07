extends Node2D
## 弓箭手的箭矢：抛物线飞行 + 目标位移预判 + 落点命中判定。

@export var speed := 520.0
@export var hit_radius := 48.0
@export var lead_factor := 0.8
## 出箭方向的随机角度偏移（度），让连续射出的箭不会完全重叠
@export var angle_jitter_deg := 2.5

var _target: Node2D = null
var _team := 0
var _damage := 0.0
## 射出这支箭的单位，用于塔楼受击时反击
var _shooter: Node2D = null
var _start := Vector2.ZERO
var _end := Vector2.ZERO
var _duration := 0.3
var _time := 0.0
var _arc_height := 80.0

@onready var _sprite: Sprite2D = $Sprite2D


func launch(shooter_team: int, target: Node2D, damage: float,
		shooter: Node2D = null) -> void:
	_team = shooter_team
	_target = target
	_damage = damage
	_shooter = shooter
	_start = global_position
	_time = 0.0

	if target == null or not is_instance_valid(target):
		_end = _start
		_duration = 0.15
		return

	var target_pos := target.global_position
	var target_vel := Vector2.ZERO
	var v = target.get("linear_velocity")
	if v != null:
		target_vel = v

	# 用当前距离估算飞行时间，再按目标速度做一次位移预判
	var est_time := _start.distance_to(target_pos) / speed
	var predicted := target_pos + target_vel * est_time * lead_factor
	est_time = _start.distance_to(predicted) / speed
	predicted = target_pos + target_vel * est_time * lead_factor

	# 以射手为轴心做微小角度抖动，箭矢落点和朝向一起偏转
	if angle_jitter_deg > 0.0:
		var to_target := predicted - _start
		if to_target.length() > 0.1:
			var jitter := deg_to_rad(randf_range(-angle_jitter_deg, angle_jitter_deg))
			predicted = _start + to_target.rotated(jitter)

	_end = predicted
	var dist := _start.distance_to(_end)
	_duration = maxf(0.12, dist / speed)
	_arc_height = clampf(dist * 0.35, 40.0, 110.0)

	if dist > 0.1:
		_sprite.rotation = (_end - _start).angle()
	_sprite.position = Vector2.ZERO


func _process(delta: float) -> void:
	_time += delta
	var t := clampf(_time / _duration, 0.0, 1.0)
	global_position = _start.lerp(_end, t)
	_sprite.position = Vector2(0, -sin(t * PI) * _arc_height)
	if t >= 1.0:
		_impact()


func _impact() -> void:
	var best: Node2D = null
	var best_dist := hit_radius
	for other in get_tree().get_nodes_in_group("units"):
		if not (other is Node2D):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == _team:
			continue
		var dist := _end.distance_to((other as Node2D).global_position)
		if dist <= hit_radius and dist < best_dist:
			best = other as Node2D
			best_dist = dist

	# 没射中单位时再判定建筑：塔身比单位大，按建筑半径放宽命中范围
	if best == null:
		var best_reach := INF
		for node in get_tree().get_nodes_in_group("attackable_buildings"):
			if not (node is Node2D):
				continue
			var t = node.get("team")
			if t == null or int(t) == _team:
				continue
			# 中立建筑默认不吃箭，只有还没拆掉的中立塔楼可以
			if int(t) < 0 and not (node.has_method("can_be_attacked_by")
					and bool(node.call("can_be_attacked_by", _team))):
				continue
			var reach := hit_radius
			if node.has_method("get_hit_radius"):
				reach += float(node.call("get_hit_radius"))
			var dist := _end.distance_to((node as Node2D).global_position)
			if dist <= reach and dist < best_reach:
				best = node as Node2D
				best_reach = dist

	if best != null and best.has_method("take_damage"):
		# 射手可能在箭飞行途中死亡；freed 对象不能传给 typed 参数
		var shooter: Node = _shooter if is_instance_valid(_shooter) else null
		best.take_damage(_damage, shooter)
	queue_free()


func _draw() -> void:
	# 地面阴影，配合上方的精灵表现抛物线高度
	draw_circle(Vector2.ZERO, 6.0, Color(0.0, 0.0, 0.0, 0.22))
