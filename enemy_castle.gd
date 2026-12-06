extends StaticBody2D
## 敌方城堡：低强度随机生成敌方单位，不参与玩家驻军/生产系统。

@export var team := 1
@export var max_units := 3
@export var spawn_interval := 6.0
@export var entrance_offset := Vector2(0, 160)
@export var walk_out_distance := 100.0
@export var walk_out_spread := 60.0
@export var enemy_scene: PackedScene = preload("res://warrior.tscn")

var _timer := 3.0


func _ready() -> void:
	add_to_group("blocking_building")


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	if _count_team_units() >= max_units:
		_timer = 1.0
		return
	_spawn_enemy()
	_timer = spawn_interval + randf_range(-1.5, 1.5)


func _count_team_units() -> int:
	var n := 0
	for unit in get_tree().get_nodes_in_group("units"):
		var t = unit.get("team")
		if t != null and int(t) == team:
			n += 1
	return n


func _spawn_enemy() -> void:
	var unit: Node2D = enemy_scene.instantiate()
	unit.set("team", team)
	unit.modulate = Color(1.0, 0.5, 0.5, 1.0)
	get_parent().add_child(unit)

	# 从城堡大门出现，再像玩家塔放兵一样慢慢走出来
	var gate := global_position + entrance_offset
	unit.global_position = gate
	var exit := gate + Vector2(
		randf_range(-walk_out_spread, walk_out_spread),
		walk_out_distance + randf_range(0.0, 30.0)
	)
	if unit.has_method("walk_out"):
		unit.walk_out(exit)
