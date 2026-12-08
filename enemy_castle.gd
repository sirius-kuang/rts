extends "res://tower.gd"
## AI 城堡/老家：继承塔楼的血量、占领、驻军、维修与金币；
## 归属 AI 时自己生产矿工挖矿、攒钱出兵，并优先猎杀玩家矿工断掉玩家收入。
## 被玩家拆掉后变中立，派 3 个兵占领即可变成玩家的出兵建筑。

## 占领小队里除了 1 个弓箭手，再配这么多剑士
const CAPTURE_SWORDS := 2
## 同一个敌军单位/建筑最多分配多少己方单位，避免全军挤在一个目标上
const MAX_ATTACKERS_PER_UNIT := 3
const MAX_ATTACKERS_PER_BUILDING := 4
## 推进时的分工：攻城、袭扰玩家矿工、前哨驻扎各留多少人
const SIEGE_SQUAD_SIZE := 3
const RAID_SQUAD_SIZE := 2
const HOLD_SQUAD_SIZE := 2
## 前哨驻扎点离己方城堡的大致距离（找不到自家前哨矿时使用）
const FORWARD_HOLD_DIST := 1200.0

## 矿工基础数量；实际目标会随自家半场金矿数和兵力成长动态提高
@export var miner_target := 3
## 动态扩矿的上限
@export var max_miner_target := 9
@export var decision_interval := 1.0
## 主动猎杀玩家矿工的搜索半径（发展型 AI 只在家门口还手）
@export var miner_hunt_radius := 520.0
## 玩家单位离己方矿工这么近就回防
@export var defend_radius := 520.0
## 玩家战斗单位进入老家周围这个半径就算进犯，空闲部队会主动接敌索敌
@export var castle_defend_radius := 1800.0
## 玩家单位进入这个距离才主动交火
@export var engage_radius := 640.0
## 战斗单位攒到这个数量才向玩家半场推进；不足时留在家附近发展
@export var push_army_size := 6
## 派兵占领中立塔楼的最大距离（要够得着玩家老家）
@export var capture_radius := 4000.0
@export var raid_reach := 120.0
## 主动切玩家矿工的小股部队规模、两次袭扰的间隔
@export var raid_squad_size := 2
@export var raid_interval := 15.0
## 有多少战斗单位会被留在自家矿工附近护卫
@export var miner_guard_size := 2
## 自家矿工被玩家矿工偷矿时，叫队友来打的概率和每次派几个人
@export var help_call_chance := 0.6
@export var help_squad_size := 2

var _decision_timer := 0.6
## 袭扰冷却，避免一有余兵就全派出去
var _raid_cooldown := 8.0
## 叫队友的冷却，避免每秒都拉人
var _help_cooldown := 0.0
## 矿工实例 id -> 正在采的矿，避免多个矿工挤同一座
var _miner_mine := {}


func _ready() -> void:
	super._ready()


func _process(delta: float) -> void:
	# 先跑塔楼自己的生产/出塔/产金/维修
	super._process(delta)
	# 被玩家占领或变中立后，不再指挥 AI
	if team != 1:
		return
	if _raid_cooldown > 0.0:
		_raid_cooldown -= delta
	if _help_cooldown > 0.0:
		_help_cooldown -= delta
	_decision_timer -= delta
	if _decision_timer > 0.0:
		return
	_decision_timer = decision_interval
	_assign_mining()
	_assign_combat()
	_maybe_produce()


## 城堡贴图本身是红色，按阵营重新染色：敌方保持原图，玩家占领后偏蓝，中立变灰
func _apply_team_visual() -> void:
	if _health_bar != null and _health_bar.has_method("set_team_color"):
		_health_bar.set_team_color(team)
	if _sprite == null:
		return
	if team < 0:
		_sprite.modulate = Color(0.52, 0.54, 0.52, 1.0) if broken \
			else Color(0.72, 0.74, 0.72, 1.0)
	elif team == 1:
		_sprite.modulate = Color.WHITE
	else:
		_sprite.modulate = Color(0.55, 0.75, 1.0, 1.0)


# ---------- 生产 ----------

func _maybe_produce() -> void:
	if team != 1 or is_producing():
		return
	var miners := _count_type("miner")
	var desired_miners := _desired_miner_count(_player_base_position())
	# 家门口有敌人时只保留基础矿工，把产能让给战斗单位
	var threatened := _under_threat()
	if miners < desired_miners and (not threatened or miners < miner_target):
		if Economy.can_afford_team(team, int(UnitTypes.COSTS["miner"])):
			ai_start_production("miner")
			return
		if miners == 0:
			return
	# 兵力不设硬上限，经济能养多少就出多少
	# 只做当前想要的兵种；买不起就攒钱，避免破坏 2 近战 : 1 远程的比例
	var preferred := _choose_combat_type()
	if Economy.can_afford_team(team, int(UnitTypes.COSTS[preferred])):
		ai_start_production(preferred)


## 动态矿工目标：自家半场金矿越多越值得扩矿，
## 但扩矿速度跟着兵力走，避免前期把金币全砸进矿工、家里没兵
func _desired_miner_count(player_base: Vector2) -> int:
	var own_mines := 0
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if node is Node2D and not _is_player_side_mine(node as Node2D, player_base):
			own_mines += 1
	var by_mines := miner_target + own_mines / 3
	var by_army := miner_target + _count_combat_units() / 2 + 1
	return clampi(mini(by_mines, by_army), miner_target, max_miner_target)


## 敌方战斗单位是否已经压到自家矿工或老家附近
func _under_threat() -> bool:
	var mine_list: Array[Node2D] = []
	for unit in get_tree().get_nodes_in_group("units"):
		if unit is Node2D and _same_team(unit) and bool(unit.get("can_mine")):
			mine_list.append(unit)
	for node in get_tree().get_nodes_in_group("units"):
		if not (node is Node2D) or _same_team(node):
			continue
		if not node.has_method("can_attack") or not bool(node.call("can_attack")):
			continue
		var other := node as Node2D
		if other.global_position.distance_to(global_position) <= defend_radius:
			return true
		for miner in mine_list:
			if other.global_position.distance_to(miner.global_position) <= defend_radius:
				return true
	return false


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


# ---------- 矿工 ----------

## AI 矿工优先挖自家半场的金矿，自家矿都占了才去玩家半场抢
func _assign_mining() -> void:
	var player_base := _player_base_position()
	var claimed := {}
	var miners: Array = []
	var units: Array = get_tree().get_nodes_in_group("units")
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit) or not bool(unit.get("can_mine")):
			continue
		miners.append(unit)
		if unit.has_method("is_mining") and unit.call("is_mining"):
			var assigned = _miner_mine.get(unit.get_instance_id())
			# 矿工也可能自己就近开矿了，按它当前的目标登记
			if not is_instance_valid(assigned) or not (assigned is Node2D):
				assigned = unit.get("_mine_target")
			if is_instance_valid(assigned) and assigned is Node2D:
				_miner_mine[unit.get_instance_id()] = assigned
				claimed[assigned.get_instance_id()] = true
			else:
				_miner_mine.erase(unit.get_instance_id())
	var own_side_free := _free_own_side_mines(player_base, claimed)
	for miner in miners:
		if miner.has_method("is_mining") and miner.call("is_mining"):
			continue
		if miner.has_method("is_idle") and not miner.call("is_idle"):
			continue
		var prefer_player_side := own_side_free <= 0
		for mine in _mine_candidates(miner, player_base, claimed, prefer_player_side):
			if miner.call("mine_at", mine):
				# mine_at 可能把矿工改派到附近更空闲的矿，按实际目标登记
				var actual = miner.get("_mine_target")
				if not (actual is Node2D) or not is_instance_valid(actual):
					actual = mine
				_miner_mine[miner.get_instance_id()] = actual
				claimed[actual.get_instance_id()] = true
				if not _is_player_side_mine(actual, player_base):
					own_side_free -= 1
				break


func _free_own_side_mines(player_base: Vector2, claimed: Dictionary) -> int:
	var n := 0
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if not (node is Node2D):
			continue
		var mine := node as Node2D
		if claimed.has(mine.get_instance_id()):
			continue
		if not _is_player_side_mine(mine, player_base):
			n += 1
	return n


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
	for node in get_tree().get_nodes_in_group("garrisonable"):
		if node is Node2D and node.has_meta("player_home"):
			return (node as Node2D).global_position
	# 旧烘焙地图没有玩家老家标记时，退而使用任意玩家阵营的塔楼
	for node in get_tree().get_nodes_in_group("garrisonable"):
		if not (node is Node2D):
			continue
		var t = node.get("team")
		if t != null and int(t) == 0:
			return (node as Node2D).global_position
	return global_position + Vector2(-1600.0, 0.0)


# ---------- 战斗 ----------

func _assign_combat() -> void:
	var my_miners: Array = []
	var units: Array = get_tree().get_nodes_in_group("units")
	for unit in units:
		if unit is Node2D and _same_team(unit) and bool(unit.get("can_mine")):
			my_miners.append(unit)
	# 兵力攒够之前只守家，发展经济和防守，不主动压向玩家半场
	var pushing := _count_combat_units() >= push_army_size
	_purge_capture_meta(units)
	var capture_tower := _pick_neutral_tower() if pushing else null
	var capture_need := 0
	var tower_broken := false
	if capture_tower != null:
		tower_broken = capture_tower.has_method("is_broken") \
			and bool(capture_tower.call("is_broken"))
		if tower_broken:
			capture_need = maxi(0,
				int(capture_tower.capture_units) - _tower_team_count(capture_tower))
	# 没攒够推进兵力时也不闲着：派小股部队去切玩家矿工
	if not pushing:
		_maybe_send_raid(units)
		_maybe_call_help(units)
	var guards_assigned := 0
	var siege_assigned := 0
	var raider_assigned := 0
	var holder_assigned := 0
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
		# 战斗目标清空后有余力：中立塔先拆开，废墟再派兵占领
		if capture_tower != null:
			var wanted := _capture_wanted_type(capture_tower, units)
			var unit_type := String(unit.get("unit_type"))
			if capture_need > 0 and (wanted == "" or unit_type == wanted):
				if _order_tower_capture(unit, capture_tower):
					capture_need -= 1
					continue
			if capture_need > 0 and wanted != "" and unit_type != wanted:
				# 占领队伍还缺指定兵种：先留着待命，别把剑士全派去拆主塔
				continue
			# 拆中立塔也限制人数，别全军围着同一座塔
			if not tower_broken \
					and _assigned_attackers(capture_tower) < MAX_ATTACKERS_PER_BUILDING \
					and unit.call("attack", capture_tower, true):
				continue
		# 推进中的部队拆成几路：攻城、切矿、前哨驻扎，其余回集结点
		if pushing:
			if siege_assigned < SIEGE_SQUAD_SIZE:
				var home := _player_home_tower()
				if home != null and unit.call("attack", home, true):
					siege_assigned += 1
					continue
			if raider_assigned < RAID_SQUAD_SIZE:
				var hunted := _nearest_player_miner(unit.global_position)
				if hunted != null and unit.call("attack", hunted, true):
					raider_assigned += 1
					continue
				var raid_dest := _raid_point(unit)
				if raid_dest != Vector2.ZERO \
						and unit.global_position.distance_to(raid_dest) > raid_reach:
					unit.call("move_to", raid_dest)
					raider_assigned += 1
					continue
			if holder_assigned < HOLD_SQUAD_SIZE:
				var hold_dest := _forward_hold_point(holder_assigned)
				holder_assigned += 1
				if unit.global_position.distance_to(hold_dest) > raid_reach:
					unit.call("move_to", hold_dest)
				continue
			var rally := _rally_point()
			if unit.global_position.distance_to(rally) > raid_reach:
				unit.call("move_to", rally)
			continue
		# 不推进时分出几个兵守在自家矿工附近，再派几个去前哨，其余在城堡门口集结
		if guards_assigned < miner_guard_size:
			var guard_dest := _guard_point(unit, my_miners, guards_assigned)
			if guard_dest != Vector2.ZERO:
				guards_assigned += 1
				if unit.global_position.distance_to(guard_dest) > raid_reach:
					unit.call("move_to", guard_dest)
				continue
		if holder_assigned < HOLD_SQUAD_SIZE:
			var hold_dest := _forward_hold_point(holder_assigned)
			holder_assigned += 1
			if unit.global_position.distance_to(hold_dest) > raid_reach:
				unit.call("move_to", hold_dest)
			continue
		var rally := _rally_point()
		if unit.global_position.distance_to(rally) > raid_reach:
			unit.call("move_to", rally)


## 已经有多少己方单位在打这个目标（按单位当前的攻击目标统计）
func _assigned_attackers(target: Node) -> int:
	var n := 0
	for unit in get_tree().get_nodes_in_group("units"):
		if not (unit is Node2D) or unit == target or not _same_team(unit):
			continue
		if unit.get("_attack_target") == target:
			n += 1
	return n


## 离城堡最近的中立塔楼：没拆掉的派兵去拆，废墟派兵去占领
func _pick_neutral_tower() -> Node2D:
	var best: Node2D = null
	var best_dist := capture_radius
	for node in get_tree().get_nodes_in_group("attackable_buildings"):
		if not (node is Node2D):
			continue
		var t = node.get("team")
		if t == null or int(t) >= 0:
			continue
		if node.has_method("is_broken") and bool(node.call("is_broken")):
			if not node.has_method("can_be_captured_by") \
					or not bool(node.call("can_be_captured_by", team)):
				continue
		elif node.has_method("can_be_attacked_by") \
				and not bool(node.call("can_be_attacked_by", team)):
			continue
		var d := global_position.distance_to((node as Node2D).global_position)
		if d <= best_dist:
			best = node as Node2D
			best_dist = d
	return best


## 塔里 + 正在赶去的己方单位数量
func _tower_team_count(tower: Node2D) -> int:
	var n := 0
	for unit in tower.get("units"):
		if is_instance_valid(unit) and unit is Node2D and _same_team(unit):
			n += 1
	for unit in get_tree().get_nodes_in_group("units"):
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if not unit.has_meta("capture_tower") or unit.get_meta("capture_tower") != tower:
			continue
		if unit.has_method("is_entering_tower") and unit.call("is_entering_tower", tower):
			n += 1
	return n


## 塔里 + 正在赶去的己方单位按兵种统计
func _tower_planned_types(tower: Node2D) -> Dictionary:
	var counts := {}
	for unit in tower.get("units"):
		if is_instance_valid(unit) and unit is Node2D and _same_team(unit):
			var t := String(unit.get("unit_type"))
			counts[t] = int(counts.get(t, 0)) + 1
	for unit in get_tree().get_nodes_in_group("units"):
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if not unit.has_meta("capture_tower") or unit.get_meta("capture_tower") != tower:
			continue
		if unit.has_method("is_entering_tower") and unit.call("is_entering_tower", tower):
			var t := String(unit.get("unit_type"))
			counts[t] = int(counts.get(t, 0)) + 1
	return counts


## 占领小队优先补 1 个弓箭手（让塔能射箭），再补剑士（受击时出塔反击）
func _capture_wanted_type(tower: Node2D, units: Array) -> String:
	var counts := _tower_planned_types(tower)
	if int(counts.get("archer", 0)) == 0 and _has_idle_type(units, "archer"):
		return "archer"
	if int(counts.get("sword", 0)) < CAPTURE_SWORDS and _has_idle_type(units, "sword"):
		return "sword"
	return ""


func _has_idle_type(units: Array, unit_type: String) -> bool:
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if not unit.has_method("can_attack") or not unit.call("can_attack"):
			continue
		if unit.has_method("is_idle") and not unit.call("is_idle"):
			continue
		if String(unit.get("unit_type")) == unit_type:
			return true
	return false


## 玩家主塔（被玩家占领/仍是玩家阵营才算目标）
func _player_home_tower() -> Node2D:
	for node in get_tree().get_nodes_in_group("garrisonable"):
		if not (node is Node2D) or not node.has_meta("player_home"):
			continue
		var t = node.get("team")
		if t != null and int(t) >= 0 and int(t) != team:
			return node as Node2D
	return null


func _order_tower_capture(unit: Node2D, tower: Node2D) -> bool:
	if unit.has_meta("capture_tower") and unit.get_meta("capture_tower") == tower:
		return false
	if not unit.has_method("enter_tower"):
		return false
	unit.set_meta("capture_tower", tower)
	unit.call("enter_tower", tower)
	return true


## 塔被抢走/拆掉后，清掉还在赶路的单位身上的占领标记
func _purge_capture_meta(units: Array) -> void:
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if not unit.has_meta("capture_tower"):
			continue
		var tower = unit.get_meta("capture_tower")
		var still_going: bool = is_instance_valid(tower) and tower is Node2D \
			and tower.has_method("is_neutral") and tower.call("is_neutral") \
			and unit.has_method("is_entering_tower") \
			and unit.call("is_entering_tower", tower)
		if not still_going:
			unit.remove_meta("capture_tower")


## 兵力不足时回到城堡门口集结待命
func _rally_point() -> Vector2:
	return global_position + entrance_offset + Vector2(0.0, RELEASE_WALK_DIST)


func _count_combat_units() -> int:
	var n := 0
	for unit in get_tree().get_nodes_in_group("units"):
		var t = unit.get("team")
		if t != null and int(t) == team and not bool(unit.get("can_mine")):
			n += 1
	return n


## 目标优先级：救矿工 > 杀玩家矿工 > 普通玩家单位
func _pick_target(unit, my_miners: Array) -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_enemy(unit, other):
			continue
		if _target_saturated(other):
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
	# 敌方战斗单位已经压进老家周围：主动接敌，不再只等它们走进 640 的接战圈
	best_dist = INF
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_enemy(unit, other) or not (other is Node2D):
			continue
		if not other.has_method("can_attack") or not bool(other.call("can_attack")):
			continue
		if _target_saturated(other):
			continue
		var other_pos: Vector2 = (other as Node2D).global_position
		if other_pos.distance_to(global_position) > castle_defend_radius:
			continue
		var d: float = unit.global_position.distance_to(other_pos)
		if d < best_dist:
			best = other as Node2D
			best_dist = d
	if best != null:
		return best
	best_dist = INF
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_enemy(unit, other) or not bool(other.get("can_mine")):
			continue
		if _target_saturated(other):
			continue
		var d: float = unit.global_position.distance_to((other as Node2D).global_position)
		if d <= miner_hunt_radius and d < best_dist:
			best = other as Node2D
			best_dist = d
	if best != null:
		return best
	var best_score := INF
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_enemy(unit, other):
			continue
		if _target_saturated(other):
			continue
		var d: float = unit.global_position.distance_to((other as Node2D).global_position)
		if d > engage_radius:
			continue
		# 距离相近时优先收割残血；权重别太大，避免为了远处残血跑进玩家半场
		var score := d + _hp_ratio(other) * 150.0
		if score < best_score:
			best = other as Node2D
			best_score = score
	# 附近没有敌军时，顺手拆玩家归属的塔楼
	for node in get_tree().get_nodes_in_group("attackable_buildings"):
		if not (node is Node2D):
			continue
		var bt = node.get("team")
		if bt == null or int(bt) < 0 or int(bt) == team:
			continue
		if _target_saturated(node, true):
			continue
		var d: float = unit.global_position.distance_to((node as Node2D).global_position)
		if d > engage_radius:
			continue
		var score := d + _hp_ratio(node) * 150.0
		if score < best_score:
			best = node as Node2D
			best_score = score
	return best


## 目标上已经挤了太多己方单位就不再往上加人
func _target_saturated(target: Node, building := false) -> bool:
	var cap := MAX_ATTACKERS_PER_BUILDING if building else MAX_ATTACKERS_PER_UNIT
	return _assigned_attackers(target) >= cap


func _hp_ratio(unit: Node) -> float:
	var h = unit.get("hp")
	var m = unit.get("max_hp")
	if h == null or m == null or float(m) <= 0.0:
		return 1.0
	return clampf(float(h) / float(m), 0.0, 1.0)


## 派一小股部队去切玩家矿工；没有矿工可切就压向玩家半场
func _maybe_send_raid(units: Array) -> void:
	if _raid_cooldown > 0.0:
		return
	var active := 0
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if not unit.has_meta("raid_squad"):
			continue
		# 袭扰单位闲下来了就释放名额，下一波重新挑人
		if unit.has_method("is_idle") and bool(unit.call("is_idle")):
			unit.remove_meta("raid_squad")
			continue
		active += 1
	if active >= raid_squad_size:
		return
	var idle: Array[Node2D] = []
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if unit.has_meta("raid_squad"):
			continue
		if not unit.has_method("can_attack") or not bool(unit.call("can_attack")):
			continue
		if unit.has_method("is_idle") and not bool(unit.call("is_idle")):
			continue
		idle.append(unit)
	if idle.is_empty():
		return
	var player_base := _player_base_position()
	idle.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		return a.global_position.distance_to(player_base) \
			< b.global_position.distance_to(player_base))
	var sent := 0
	for unit in idle:
		if active + sent >= raid_squad_size:
			break
		var ordered := false
		var target := _nearest_player_miner(unit.global_position)
		if target != null:
			ordered = bool(unit.call("attack", target, true))
		if not ordered:
			var dest := _raid_point(unit)
			if dest != Vector2.ZERO \
					and unit.global_position.distance_to(dest) > raid_reach:
				unit.call("move_to", dest)
				ordered = true
		if ordered:
			unit.set_meta("raid_squad", true)
			sent += 1
	if sent > 0:
		_raid_cooldown = raid_interval


## 自家矿工被玩家矿工贴近偷矿时，大概率叫几个队友过去打
func _maybe_call_help(units: Array) -> void:
	if _help_cooldown > 0.0:
		return
	var intruder := _intruding_player_miner(units)
	if intruder == null:
		return
	if randf() > help_call_chance:
		_help_cooldown = 2.0
		return
	var idle: Array[Node2D] = []
	for unit in units:
		if not (unit is Node2D) or not _same_team(unit):
			continue
		if unit.has_meta("raid_squad"):
			continue
		if not unit.has_method("can_attack") or not bool(unit.call("can_attack")):
			continue
		if unit.has_method("is_idle") and not bool(unit.call("is_idle")):
			continue
		idle.append(unit)
	idle.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		return a.global_position.distance_to(intruder.global_position) \
			< b.global_position.distance_to(intruder.global_position))
	var sent := 0
	for unit in idle:
		if sent >= help_squad_size:
			break
		if unit.call("attack", intruder, true):
			sent += 1
	if sent > 0:
		_help_cooldown = 8.0


## 靠近己方矿工的玩家矿工（偷矿者）
func _intruding_player_miner(units: Array) -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	for unit in units:
		if not (unit is Node2D) or not is_instance_valid(unit):
			continue
		var t = unit.get("team")
		if t == null or int(t) != 0 or not bool(unit.get("can_mine")):
			continue
		for miner in units:
			if not (miner is Node2D) or not _same_team(miner):
				continue
			if not bool(miner.get("can_mine")):
				continue
			var d: float = (unit as Node2D).global_position.distance_to(
				(miner as Node2D).global_position)
			if d <= defend_radius and d < best_dist:
				best = unit as Node2D
				best_dist = d
	return best


func _nearest_player_miner(from: Vector2) -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	for unit in get_tree().get_nodes_in_group("units"):
		if not (unit is Node2D) or not is_instance_valid(unit):
			continue
		var t = unit.get("team")
		if t == null or int(t) != 0:
			continue
		if not bool(unit.get("can_mine")):
			continue
		var d := from.distance_to((unit as Node2D).global_position)
		if d < best_dist:
			best = unit as Node2D
			best_dist = d
	return best


## 前哨驻扎点：优先停在自家半场最靠前的金矿附近，多个单位左右错开
func _forward_hold_point(slot: int) -> Vector2:
	var player_base := _player_base_position()
	var dir := player_base - global_position
	if dir.length() < 1.0:
		dir = Vector2.LEFT
	dir = dir.normalized()
	var anchor := global_position + dir * FORWARD_HOLD_DIST
	var best_dist := INF
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if not (node is Node2D):
			continue
		var mine := node as Node2D
		if _is_player_side_mine(mine, player_base):
			continue
		var d := mine.global_position.distance_to(player_base)
		if d < best_dist:
			best_dist = d
			anchor = mine.global_position
	var side := Vector2(-dir.y, dir.x)
	var offset := (float(slot) - float(HOLD_SQUAD_SIZE - 1) * 0.5) * 90.0
	return anchor + side * offset


## 护卫点：离玩家半场最近的自家矿工外侧，多个护卫左右错开
func _guard_point(_unit, my_miners: Array, slot: int) -> Vector2:
	var player_base := _player_base_position()
	var target: Node2D = null
	var best_dist := INF
	for miner in my_miners:
		if not (miner is Node2D) or not is_instance_valid(miner):
			continue
		var d: float = (miner as Node2D).global_position.distance_to(player_base)
		if d < best_dist:
			target = miner as Node2D
			best_dist = d
	if target == null:
		return Vector2.ZERO
	var away := target.global_position - player_base
	if away.length() < 1.0:
		away = Vector2.DOWN
	away = away.normalized()
	var side := Vector2(-away.y, away.x)
	return target.global_position + away * 70.0 + side * float(slot) * 45.0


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
