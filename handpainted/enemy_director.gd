extends Node
## 敌方战略编排：决定哪座塔激活、用什么编制。
##   开局：主塔驻守 + 离玩家塔最近的 2 座小塔突袭
##   玩家占领一座小塔：激活离它最近的休眠塔
##   主塔被打：全部激活（永久）

const GoldMine = preload("res://handpainted/gold_mine.gd")

const MODE_DORMANT := 0
const MODE_GARRISON := 1
const MODE_RAIDER := 2

## 首发的两座小塔：都被玩家占领后，主塔才加入战斗
var _first_wave: Array = []
var _main_ref = null
var _main_joined := false


func _ready() -> void:
	add_to_group("enemy_director")
	await get_tree().process_frame
	_initial_activation()


func _initial_activation() -> void:
	var towers: Array = get_tree().get_nodes_in_group("enemy_tower")
	var main = _main_tower(towers)
	_main_ref = main

	var anchor := Vector2.ZERO
	if main != null and main is Node2D:
		anchor = (main as Node2D).global_position

	var player_tower = _nearest_player_tower(anchor)

	if main != null:
		main.set_mode(MODE_GARRISON)

	if player_tower == null:
		return

	var small: Array = []
	for t in towers:
		if t != main:
			small.append(t)

	var anchor_tower: Node2D = player_tower as Node2D
	small.sort_custom(func(a, b) -> bool:
		var da: float = a.global_position.distance_to(anchor_tower.global_position)
		var db: float = b.global_position.distance_to(anchor_tower.global_position)
		return da < db)

	# 离玩家塔最近的一座 20 秒后发兵，第二座 30 秒后
	var delays := [20.0, 30.0]
	_first_wave.clear()
	for i in mini(2, small.size()):
		small[i].first_raid_delay = delays[i]
		small[i].set_mode(MODE_RAIDER)
		_first_wave.append(small[i])


func on_main_attacked() -> void:
	var nodes: Array = get_tree().get_nodes_in_group("enemy_tower")
	for t in nodes:
		if is_instance_valid(t):
			t.set_mode(MODE_RAIDER)


func on_tower_captured(tower: Node2D) -> void:
	# 首发的两座小塔都被占领后，主塔进场
	if _first_wave.has(tower):
		_first_wave.erase(tower)
		if _first_wave.is_empty():
			_activate_main()

	var best = null
	var best_dist := INF
	var nodes: Array = get_tree().get_nodes_in_group("enemy_tower")
	for t in nodes:
		if t == tower or not is_instance_valid(t):
			continue
		if int(t.mode) != MODE_DORMANT:
			continue
		var d: float = t.global_position.distance_to(tower.global_position)
		if d < best_dist:
			best_dist = d
			best = t
	if best != null:
		best.set_mode(MODE_RAIDER)


## 玩家偷挖受保护的矿：只惊动管这座矿的那座塔。
## 必须按"离矿最近的塔"判断，而不是"离矿最近的休眠塔"：
## 玩家在自家门口挖矿时，最近的塔往往正在突袭；若这时去挑一座
## 远处的休眠塔叫醒，就会跳过顺序激活，把地图另一头的塔提前拉进战斗。
func activate_nearest(pos: Vector2) -> void:
	var nearest = null
	var nearest_dist := INF
	var nodes: Array = get_tree().get_nodes_in_group("enemy_tower")
	for t in nodes:
		if not is_instance_valid(t) or not (t is Node2D):
			continue
		var d: float = (t as Node2D).global_position.distance_to(pos)
		if d < nearest_dist:
			nearest_dist = d
			nearest = t
	# 离最近的塔都超出它的警戒范围，说明这矿不归任何塔管
	if nearest == null or nearest_dist > GoldMine.GUARD_RADIUS:
		return
	# 最近的塔已经在出兵或驻守了，不需要再惊醒别的塔
	if int(nearest.mode) != MODE_DORMANT:
		return
	nearest.set_mode(MODE_RAIDER)


## 主塔加入战斗：出兵速度是小塔的 1.5 倍
func _activate_main() -> void:
	if _main_joined:
		return
	if _main_ref == null or not is_instance_valid(_main_ref):
		return
	_main_joined = true
	_main_ref.raid_speed_scale = 2.0
	_main_ref.first_raid_delay = 0.0
	_main_ref.set_mode(MODE_RAIDER)


func _main_tower(towers: Array):
	for t in towers:
		if t.is_main:
			return t
	return null


func _nearest_player_tower(from: Vector2):
	var best = null
	var best_dist := INF
	for n in get_tree().get_nodes_in_group("player_tower"):
		if not (n is Node2D):
			continue
		var t := n as Node2D
		var d := from.distance_to(t.global_position)
		if d < best_dist:
			best_dist = d
			best = t
	return best
