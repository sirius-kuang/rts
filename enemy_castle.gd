extends StaticBody2D
## AI 城堡：和玩家使用完全相同的兵种场景与属性（血量一致，只染红区分），
## 自己生产矿工挖矿、攒钱出兵，并优先猎杀玩家矿工来断掉玩家收入。

@export var team := 1
@export var max_units := 8
@export var miner_target := 2
@export var entrance_offset := Vector2(0, 160)
@export var walk_out_distance := 100.0
@export var walk_out_spread := 60.0
@export var decision_interval := 1.0
## 主动猎杀玩家矿工的搜索半径
@export var miner_hunt_radius := 1400.0
## 玩家单位离己方矿工这么近就回防
@export var defend_radius := 520.0
@export var raid_reach := 120.0

var _produce_type := ""
var _produce_left := 0.0
var _decision_timer := 0.6
## 矿工实例 id -> 正在采的矿，避免多个矿工挤同一座
var _miner_mine := {}


func _ready() -> void:
	add_to_group("blocking_building")


func _process(delta: float) -> void:
	if _produce_type != "":
		_produce_left -= delta
		if _produce_left <= 0.0:
			_finish_production()
	_decision_timer -= delta
	if _decision_timer > 0.0:
		return
	_decision_timer = decision_interval
	_assign_mining()
	_assign_combat()
	_maybe_produce()


# ---------- 生产 ----------

func _maybe_produce() -> void:
	if _produce_type != "":
		return
	var miners := _count_type("miner")
	if miners < miner_target:
		if Economy.can_afford_team(team, int(UnitTypes.COSTS["miner"])):
			_start_production("miner")
			return
		if miners == 0:
			return
	var combat := _count_team_units() - miners
	if combat >= max_units:
		return
	# 只做当前想要的兵种；买不起就攒钱，避免破坏 2 近战 : 1 远程的比例
	var preferred := _choose_combat_type()
	if Economy.can_afford_team(team, int(UnitTypes.COSTS[preferred])):
		_start_production(preferred)


## 近战/远程选择：先保证 2:1 的前排比例，再根据玩家阵容反制
func _choose_combat_type() -> String:
	var swords := _count_type("sword")
	var archers := _count_type("archer")
	var enemy_swords := _count_type_for(0, "sword")
	var enemy_archers := _count_type_for(0, "archer")
	if enemy_archers > enemy_swords + 1:
		return "sword"   # 对面远程多，多出近战贴身
	if enemy_swords > enemy_archers + 1:
		return "archer"  # 对面近战多，多出远程风筝
	if archers * 2 < swords:
		return "archer"
	return "sword"


func _start_production(unit_type: String) -> void:
	var cost := int(UnitTypes.COSTS.get(unit_type, 0))
	if not Economy.spend_team(team, cost):
		return
	_produce_type = unit_type
	_produce_left = float(UnitTypes.PRODUCE_TIMES.get(unit_type, 2.5))


func _finish_production() -> void:
	var unit_type := _produce_type
	_produce_type = ""
	var scene: PackedScene = UnitTypes.SCENES[unit_type]
	var unit: Node2D = scene.instantiate()
	# 和玩家同一个场景，max_hp / 攻击 / 射程完全相同，只做阵营染色
	unit.set("team", team)
	unit.modulate = Color(1.0, 0.5, 0.5, 1.0)
	get_tree().current_scene.add_child(unit)
	var gate := global_position + entrance_offset
	unit.global_position = gate
	var exit := gate + Vector2(
		randf_range(-walk_out_spread, walk_out_spread),
		walk_out_distance + randf_range(0.0, 30.0))
	if unit.has_method("walk_out"):
		unit.call("walk_out", exit)


# ---------- 矿工 ----------

## AI 矿工优先去玩家那一侧的金矿：离玩家基地比离自家城堡近的矿
func _assign_mining() -> void:
	var player_base := _player_base_position()
	var claimed := {}
	var own_miners := 0
	var miners: Array = []
	var units: Array = get_tree().get_nodes_in_group("units")
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit) or not bool(unit.get("can_mine")):
			continue
		miners.append(unit)
		if unit.has_method("is_mining") and unit.call("is_mining"):
			var assigned = _miner_mine.get(unit.get_instance_id())
			if assigned is Node2D and is_instance_valid(assigned):
				claimed[assigned.get_instance_id()] = true
				if not _is_player_side_mine(assigned, player_base):
					own_miners += 1
			else:
				_miner_mine.erase(unit.get_instance_id())
	for miner in miners:
		if miner.has_method("is_mining") and miner.call("is_mining"):
			continue
		if miner.has_method("is_idle") and not miner.call("is_idle"):
			continue
		# 第一个矿工先吃自家矿，后续矿工再去玩家半场抢矿
		var prefer_player_side := own_miners > 0
		for mine in _mine_candidates(miner, player_base, claimed, prefer_player_side):
			if miner.call("mine_at", mine):
				_miner_mine[miner.get_instance_id()] = mine
				claimed[mine.get_instance_id()] = true
				if not _is_player_side_mine(mine, player_base):
					own_miners += 1
				break


func _is_player_side_mine(mine: Node2D, player_base: Vector2) -> bool:
	return mine.global_position.distance_to(player_base) \
		< mine.global_position.distance_to(global_position)


func _mine_candidates(miner, player_base: Vector2, claimed: Dictionary,
		prefer_player_side: bool) -> Array[Node2D]:
	var preferred: Array[Node2D] = []
	var fallback: Array[Node2D] = []
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if not (node is Node2D):
			continue
		var mine := node as Node2D
		if claimed.has(mine.get_instance_id()):
			continue
		var player_side := _is_player_side_mine(mine, player_base)
		if player_side == prefer_player_side:
			preferred.append(mine)
		else:
			fallback.append(mine)
	preferred.sort_custom(_closer_to.bind(miner))
	fallback.sort_custom(_closer_to.bind(miner))
	preferred.append_array(fallback)
	return preferred


func _closer_to(a, b, miner) -> bool:
	return miner.global_position.distance_to(a.global_position) \
		< miner.global_position.distance_to(b.global_position)


func _player_base_position() -> Vector2:
	var tower := get_tree().get_first_node_in_group("garrisonable")
	if tower is Node2D:
		return (tower as Node2D).global_position
	return global_position + Vector2(-1600.0, 0.0)


# ---------- 战斗 ----------

func _assign_combat() -> void:
	var my_miners: Array = []
	var units: Array = get_tree().get_nodes_in_group("units")
	for unit in units:
		if unit is Node2D and _same_team(unit) and bool(unit.get("can_mine")):
			my_miners.append(unit)
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if not unit.has_method("can_attack") or not unit.call("can_attack"):
			continue
		if unit.has_method("is_idle") and not unit.call("is_idle"):
			continue
		var target := _pick_target(unit, my_miners)
		if target != null and unit.call("attack", target):
			continue
		var raid := _raid_point(unit)
		if raid != Vector2.ZERO and unit.global_position.distance_to(raid) > raid_reach:
			unit.call("move_to", raid)


## 目标优先级：救矿工 > 杀玩家矿工 > 普通玩家单位
func _pick_target(unit, my_miners: Array) -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_enemy(unit, other):
			continue
		var other_pos: Vector2 = (other as Node2D).global_position
		for miner in my_miners:
			if other_pos.distance_to(miner.global_position) <= defend_radius:
				var d: float = unit.global_position.distance_to(other_pos)
				if d < best_dist:
					best = other as Node2D
					best_dist = d
				break
	if best != null:
		return best
	best_dist = INF
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_enemy(unit, other) or not bool(other.get("can_mine")):
			continue
		var d: float = unit.global_position.distance_to((other as Node2D).global_position)
		if d <= miner_hunt_radius and d < best_dist:
			best = other as Node2D
			best_dist = d
	if best != null:
		return best
	best_dist = INF
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_enemy(unit, other):
			continue
		var d: float = unit.global_position.distance_to((other as Node2D).global_position)
		if d <= 900.0 and d < best_dist:
			best = other as Node2D
			best_dist = d
	return best


## 没有目标时压向玩家半场的金矿；找不到这种矿就压向玩家基地
func _raid_point(unit) -> Vector2:
	var player_base := _player_base_position()
	var best := player_base
	var best_dist := INF
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if not (node is Node2D):
			continue
		var mine := node as Node2D
		if mine.global_position.distance_to(player_base) \
				>= mine.global_position.distance_to(global_position):
			continue
		var d: float = unit.global_position.distance_to(mine.global_position)
		if d < best_dist:
			best = mine.global_position
			best_dist = d
	return best


func _same_team(unit: Node) -> bool:
	var t = unit.get("team")
	return t != null and int(t) == team


func _is_enemy(from_unit: Node2D, other: Node) -> bool:
	if other == from_unit or not (other is Node2D):
		return false
	var t = other.get("team")
	return t != null and int(t) != team


# ---------- 统计 ----------

func _count_type(unit_type: String) -> int:
	return _count_type_for(team, unit_type)


func _count_type_for(team_id: int, unit_type: String) -> int:
	var n := 0
	for unit in get_tree().get_nodes_in_group("units"):
		var t = unit.get("team")
		if t == null or int(t) != team_id:
			continue
		if String(unit.get("unit_type")) == unit_type:
			n += 1
	return n


func _count_team_units() -> int:
	var n := 0
	for unit in get_tree().get_nodes_in_group("units"):
		var t = unit.get("team")
		if t != null and int(t) == team:
			n += 1
	return n
