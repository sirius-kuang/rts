extends RigidBody2D

## 通用士兵：A* 寻路移动、单位间避让、攻击、进塔。
## 使用 RigidBody2D，碰撞时由物理引擎按质量交换动量，可以推动其他单位。

const SPEED := 75.0
const ACCEL := 1600.0
const IDLE_BRAKE := 900.0
const ATTACK_BRAKE := 2200.0
const RELEASE_WALK_SPEED := 27.5
const WAYPOINT_DIST := 16.0
const ARRIVE_DIST := 6.0
const AVOID_RADIUS := 72.0
const AVOID_WEIGHT := 0.35
const ENTER_DIST := 30.0
const ATTACK_ANIM_TIME := 0.5
const STUCK_TIME := 0.6
## 出塔时前方这个距离内有友军就停下挤堆，避免一直顶着前面的兵走
const CROWD_STOP_DIST := 80.0
## 包围走位：离目标包围位小于这个距离就算到位
const SURROUND_SLOT_DIST := 40.0
## 进入攻击距离后最多再绕这么久，随后就地进攻
const SURROUND_WAIT_LIMIT := 1.5
## 贴近到攻击目标这个距离内就不再朝它推，避免把敌人一路顶走
const NO_PUSH_DIST := 88.0
## 矿工离金矿中心多近可以开始挖
const MINE_DIST := 160.0
## 最终贴近矿堆的工作距离
const MINE_WORK_DIST := 66.0
## 涉水移动速度比例
const WATER_SPEED_FACTOR := 0.55
## 入水时贴图下沉 1/4 格，并在水线以下裁掉身体下 1/4
const WATER_SINK := 16.0
const WATER_CLIP_LOCAL_Y := 18.0
const WATER_SINK_SHADER := preload("res://water_sink.gdshader")
const DUST_TEXTURE := preload("res://graphics/particles/Dust_01.png")
const WATER_SPLASH_TEXTURE := preload("res://graphics/particles/Water_Splash.png")

static var _dust_frames: SpriteFrames
static var _ripple_texture: AtlasTexture

@export var unit_type := "archer"
@export var idle_animation := "stand"
@export var run_animation := "right_move"
@export var attack_animation := ""
@export var team := 0

@export var max_hp := 100.0
@export var attack_damage := 20.0
@export var attack_range := 78.0
@export var attack_cooldown := 0.9
## 视野范围：发现敌人后会追击；约等于弓箭手攻击距离的 1.5 倍
@export var vision_range := 432.0
## 行军途中主动接敌的半径。远小于视野，避免士兵被远处的敌人吸走而走不到目标。
@export var encounter_radius := 150.0
## 行军途中不与同胞碰撞，避免窄路上互相顶死
@export var ignore_friendly_while_moving := true
## 打开后会把“卡住不动”的单位状态打到输出面板，用于排查寻路问题
@export var debug_motion := false
## AI 优先级行为：数组靠前的先判断，条件满足即执行
@export var behaviors: Array[HpUnitBehavior] = []
## 矿工能力：右键金矿后前往挖掘；不会自己寻找金矿
@export var can_mine := false
@export var mine_duration := 3.0
@export var mine_gold_min := 5
@export var mine_gold_max := 25
@export var mine_animation := "mine"
## 有箭矢场景时用远程实体攻击；空则近战即时伤害
@export var projectile_scene: PackedScene = null

# 选中圈（在检查器里调，你的精灵是 192x192，角色本体只占中间一块）
@export var ring_enabled := true
@export var ring_radius := 34.0
@export var ring_offset := Vector2(4.5, 12.0)   # 膝盖高度

var is_selected := false:
	set(value):
		is_selected = value
		queue_redraw()

var show_attack_range := false:
	set(value):
		show_attack_range = value
		queue_redraw()

var hp := 0.0

var _state := "idle"          # idle / move / enter / attack / dead
var _target := Vector2.ZERO
var _path := PackedVector2Array()
var _path_index := 0
var _enter_tower: Node2D = null
var _attack_target: Node2D = null
## 死斗锁定：和单位交战期间不再接受任何指令，直到一方倒下
var _engaged := false
## 战略目标（敌方塔放兵时设置）：行军到这座塔，路上只打近身单位
var _objective_tower: Node2D = null
var _surrounding := false
var _surround_angle := 0.0
var _surround_radius := 0.0
var _surround_wait := 0.0
var _attack_timer := 0.0
var _attack_anim_left := 0.0
var _chase_timer := 0.0
var _last_pos := Vector2.ZERO
var _stuck_time := 0.0
## 被同伴挤住时的重试次数
var _stuck_retry := 0
var _dbg_timer := 0.0
var _walk_speed := SPEED
var _straight_move := false
var _auto_attack_timer := 0.0
## 被友军堵住动不了超过这个时间就停下，不再硬挤
var _blocked_time := 0.0
## 矿工是否正在矿上持续产金
var _mine_earning := false
var _mine_income_key := ""
## 交战中收到新的移动指令后，本次寻路不再自动接敌，保证能撤出来
var _suppress_auto_engage := false
## 接近楼梯时临时忽略单位间碰撞并关闭避让，避免在窄楼梯口互相顶死
var _stair_mode := false
var _exposed_high := false
var _base_layer := 4
var _base_mask := 7
var _pathfinder: Node = null
## 最近一次手动指定的目的地，供 MOVE_TO 行为使用
var _ai_destination := Vector2.ZERO
var _has_ai_destination := false
var _ai_timer := 0.0
var _mine_target: Node2D = null
var _mine_timer := 0.0
var _mine_approach_time := 0.0
var _sprite_base_position := Vector2.ZERO
var _sink_material: ShaderMaterial
var _in_water := false
var _walk_fx_timer := 0.0

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _health_bar = get_node_or_null("HealthBar")


func _ready() -> void:
	hp = max_hp
	_update_health_bar()
	gravity_scale = 0.0
	lock_rotation = true
	linear_damp = 0.0
	can_sleep = false
	linear_velocity = Vector2.ZERO
	_base_layer = collision_layer
	_base_mask = collision_mask
	set_meta("unit_type", unit_type)
	add_to_group("units")
	if team == 0:
		add_to_group("selectable")     # selection.gd 靠这个组认出玩家单位
	_target = global_position
	_last_pos = global_position
	_sprite_base_position = _sprite.position
	_sink_material = ShaderMaterial.new()
	_sink_material.shader = WATER_SINK_SHADER
	_sprite.material = _sink_material
	_ensure_default_behaviors()


# ---------- 外部命令 ----------

func _clear_mining() -> void:
	_set_mine_earning(false)
	_release_mine_claim()
	_mine_target = null
	_mine_timer = 0.0
	_mine_approach_time = 0.0


func move_to(world_pos: Vector2) -> void:
	if _engaged:
		return                      # 死斗中不听指挥
	world_pos = _clamp_to_map(world_pos)
	_clear_mining()
	# 正在交战时给的新移动指令 = 脱离战斗，本次寻路途中不再自动接敌
	if _state == "attack":
		_suppress_auto_engage = true
	elif _state != "move":
		_suppress_auto_engage = false

	_state = "move"
	_enter_tower = null
	_attack_target = null
	_surrounding = false
	_target = world_pos
	_walk_speed = SPEED
	_straight_move = false
	_last_pos = global_position
	_stuck_time = 0.0
	_auto_attack_timer = 0.0
	_blocked_time = 0.0
	_repath(world_pos)


## 记录供 MOVE_TO 优先级使用的指定地点（右键移动时由 selection.gd 调用）
func set_ai_destination(world_pos: Vector2) -> void:
	_ai_destination = world_pos
	_has_ai_destination = true


## 从塔里慢慢直线走出，出塔和训练出塔都用这个
func walk_out(world_pos: Vector2) -> void:
	world_pos = _clamp_to_map(world_pos)
	_clear_mining()
	_suppress_auto_engage = false
	_state = "move"
	_enter_tower = null
	_attack_target = null
	_surrounding = false
	_target = world_pos
	_path = PackedVector2Array([world_pos])
	_path_index = 0
	_walk_speed = RELEASE_WALK_SPEED
	_straight_move = true
	_last_pos = global_position
	_stuck_time = 0.0
	_blocked_time = 0.0
	_skip_reached_points()


func enter_tower(tower: Node2D) -> void:
	if _engaged:
		return                      # 死斗中不听指挥
	if tower == null or not is_instance_valid(tower):
		return
	_clear_mining()
	_suppress_auto_engage = false
	_state = "enter"
	_enter_tower = tower
	_attack_target = null
	_surrounding = false
	_walk_speed = SPEED
	_straight_move = false
	if tower.has_method("get_entrance_position"):
		_target = tower.get_entrance_position()
	else:
		_target = tower.global_position
	_last_pos = global_position
	_stuck_time = 0.0
	_blocked_time = 0.0
	_repath(_target)


## 只找敌方"单位"（排除建筑），用于行军途中主动接敌
func _find_nearest_unit_enemy(max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		if other.is_in_group("blocking_building"):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == team:
			continue
		var dist := global_position.distance_to((other as Node2D).global_position)
		if dist < best_dist:
			best = other as Node2D
			best_dist = dist
	return best


## 设定战略目标：敌方塔放兵时调用，士兵会一路打到这座塔
func set_objective(tower: Node2D) -> void:
	_objective_tower = tower


## 是否处于死斗锁定状态
func is_engaged() -> bool:
	return _engaged


## 攻击时要贴近的那个点：建筑用门口，否则用自身位置
## （用建筑中心会让单位只能贴到塔身北侧，永远走不到正面）
func _aim_point(target: Node2D) -> Vector2:
	if target.has_method("get_entrance_position"):
		return target.get_entrance_position()
	return target.global_position


## 目标"身体半径"：建筑按碰撞盒较小边的一半算，普通单位算 0
func _target_hit_radius(target: Node2D) -> float:
	if target.has_method("get_hit_radius"):
		return float(target.get_hit_radius())
	return 0.0


func attack(target: Node2D) -> bool:
	if not can_attack() or target == null or not is_instance_valid(target):
		return false
	var target_team = target.get("team")
	if target_team != null and int(target_team) == team:
		return false
	_clear_mining()
	_state = "attack"
	_attack_target = target
	# 和"单位"交战才锁定；打建筑不算死斗，随时可以拉走
	_engaged = not target.is_in_group("blocking_building")
	_surrounding = false
	_enter_tower = null
	_walk_speed = SPEED
	_straight_move = false
	_attack_timer = 0.0
	_chase_timer = 0.0
	_target = _aim_point(target)
	_last_pos = global_position
	_stuck_time = 0.0
	_repath(_target)
	return true


## 多单位围攻：先走到目标周围指定角度的包围位，再从那个方向进攻
func attack_surround(target: Node2D, angle: float, radius: float) -> bool:
	if not attack(target):
		return false
	_surrounding = true
	_surround_angle = angle
	_surround_radius = radius
	_surround_wait = 0.0
	_target = _approach_point(target.global_position)
	_repath(_target)
	return true


func _approach_point(target_pos: Vector2) -> Vector2:
	if not _surrounding:
		return target_pos
	return target_pos + Vector2.from_angle(_surround_angle) * _surround_radius


func can_attack() -> bool:
	return attack_animation != "" and attack_damage > 0.0


func stop_orders() -> void:
	_clear_mining()
	_suppress_auto_engage = false
	_state = "idle"
	_enter_tower = null
	_attack_target = null
	_surrounding = false
	_has_ai_destination = false
	_path = PackedVector2Array()
	linear_velocity = Vector2.ZERO
	_walk_speed = SPEED
	_straight_move = false
	_last_pos = global_position
	_stuck_time = 0.0
	_blocked_time = 0.0


func take_damage(amount: float) -> void:
	hp -= amount
	_update_health_bar()
	if hp <= 0.0:
		_set_mine_earning(false)      # 死了要先停止产金，否则收入会一直挂在账户上
		_release_mine_claim()
		_die()


## 把当前血量同步到头顶血条。血条是可选的，没有这个子节点就跳过。
func _update_health_bar() -> void:
	if _health_bar != null:
		_health_bar.set_health(hp, max_hp)


# ---------- 主循环 ----------

func _physics_process(delta: float) -> void:
	if _state == "dead":
		return
	# 死斗锁只对“正在交战”有效：状态一旦离开 attack 就解除，
	# 否则单位会因为死斗锁没清掉而永久不接受任何指令
	if _engaged and _state != "attack":
		_engaged = false
	_update_stair_mode()
	_update_depth()
	_debug_motion(delta)
	match _state:
		"move":
			_update_move(delta)
		"enter":
			_update_enter(delta)
		"attack":
			_update_attack(delta)
		"mine":
			_update_mine(delta)
		_:
			_update_idle(delta)
	_damp_velocity_into_target()
	_update_water_visual(delta)
	_update_walk_fx(delta)
	# 圈的遮挡随位置变化，移动/缩放时需要重画
	if show_attack_range or is_selected:
		queue_redraw()


## 贴身时去掉朝向目标的推力，让单位绕行而不是把目标顶走
func _damp_velocity_into_target() -> void:
	var target := _attack_target
	if target == null or not is_instance_valid(target):
		return
	var to_target := target.global_position - global_position
	var dist := to_target.length()
	if dist <= 0.01 or dist >= NO_PUSH_DIST:
		return
	var dir := to_target / dist
	var inward := linear_velocity.dot(dir)
	if inward > 0.0:
		linear_velocity -= dir * inward


func _update_idle(delta: float) -> void:
	# self-heal: a unit holding an objective must never idle forever
	if _objective_tower != null and is_instance_valid(_objective_tower):
		move_to(_objective_tower.global_position)
		return

	# 没有命令时缓慢刹车；被其他单位撞到会保留一部分动量继续滑动
	linear_velocity = linear_velocity.move_toward(Vector2.ZERO, IDLE_BRAKE * delta)
	if linear_velocity.length() > 8.0:
		_play_run()
	else:
		_play_idle()

	# 待命时按优先级行为表行动：追击、逃跑、前往指定地点或原地待命
	_ai_timer -= delta
	if _ai_timer <= 0.0:
		_ai_timer = 0.2
		_run_priority_ai()


func _run_priority_ai() -> void:
	if behaviors.is_empty():
		return
	var enemy_count := _count_enemies_in_vision()
	var hp_ratio: float = hp / max_hp if max_hp > 0.0 else 1.0
	for row in behaviors:
		if row == null or not row.enabled:
			continue
		if enemy_count < row.enemies_at_least:
			continue
		if hp_ratio > row.hp_below:
			continue
		# 已经交战时，优先级高于攻击的行（逃跑/前往/待命）仍可打断；
		# 走到攻击行说明应该继续当前的追击/攻击，不再重复下发命令
		if _state == "attack" and row.action == HpUnitBehavior.Action.ATTACK:
			return
		if _state == "mine" and row.action == HpUnitBehavior.Action.MINE:
			return
		if _execute_behavior(row):
			return


## 执行一条命中的行为；返回 false 表示条件虽满足但当前做不了，继续看下一行
func _execute_behavior(row: HpUnitBehavior) -> bool:
	match row.action:
		HpUnitBehavior.Action.ATTACK:
			if not can_attack():
				return false
			var attack_enemy := _find_nearest_enemy(vision_range)
			if attack_enemy == null:
				return false
			return attack(attack_enemy)
		HpUnitBehavior.Action.FLEE:
			var flee_enemy := _find_nearest_enemy(vision_range)
			if flee_enemy == null:
				return false
			var away := global_position - flee_enemy.global_position
			if away.length() < 0.01:
				away = Vector2.DOWN
			var flee_dest := global_position + away.normalized() * maxf(row.flee_distance, 64.0)
			var flee_pf := _get_pathfinder()
			if flee_pf != null and flee_pf.has_method("resolve_open_goal"):
				flee_dest = flee_pf.resolve_open_goal(flee_dest, 3)
			_move_ignoring_enemies(flee_dest)
			return true
		HpUnitBehavior.Action.MOVE_TO:
			var move_dest := row.destination
			if row.use_unit_destination:
				if not _has_ai_destination:
					return false
				move_dest = _ai_destination
			if global_position.distance_to(move_dest) <= ARRIVE_DIST * 2.0:
				return false
			var move_pf := _get_pathfinder()
			if move_pf != null and move_pf.has_method("resolve_open_goal"):
				move_dest = move_pf.resolve_open_goal(move_dest)
			_move_ignoring_enemies(move_dest)
			return true
		HpUnitBehavior.Action.MINE:
			if not can_mine:
				return false
			var found := _find_mine_with_stand()
			if found.is_empty():
				return false
			var mine_node: Node2D = found["mine"]
			var mine_stand: Vector2 = found["stand"]
			_start_mining(mine_node, mine_stand)
			return true
		HpUnitBehavior.Action.HOLD:
			stop_orders()
			return true
	return false


## 执行 AI 移动时暂时无视敌人，抵达后由下一次待命决策接管
func _move_ignoring_enemies(dest: Vector2) -> void:
	move_to(dest)
	_suppress_auto_engage = true


## 外部（右键金矿）命令：矿工自己去挖这座矿
func mine_at(mine: Node2D) -> bool:
	if not can_mine or mine == null or not is_instance_valid(mine):
		return false
	var stand := _mine_stand_point(mine)
	if not _mine_stand_valid(mine, stand):
		return false
	var pf := _get_pathfinder()
	if pf != null and pf.has_method("is_reachable") and not pf.is_reachable(global_position, stand):
		return false
	_start_mining(mine, stand)
	return true


func _mine_stand_point(mine: Node2D) -> Vector2:
	# 金矿位置固定，可站立点只算一次；优先站到矿群外侧，面朝矿
	if mine.has_meta("stand_point"):
		return mine.get_meta("stand_point")
	var stand := mine.global_position
	var pf := _get_pathfinder()
	if pf != null and pf.has_method("resolve_open_goal"):
		var outward: Vector2 = mine.get_meta("outward", Vector2.DOWN)
		var preferred := mine.global_position + outward * 56.0
		stand = pf.resolve_open_goal(preferred, 2)
		if stand.distance_to(preferred) > 80.0:
			stand = pf.resolve_open_goal(mine.global_position, 2)
	mine.set_meta("stand_point", stand)
	return stand


## 有可站立格且够得着才算能挖；被矿群完全包围的内部矿会返回 false
func _mine_stand_valid(mine: Node2D, stand: Vector2) -> bool:
	var dist := stand.distance_to(mine.global_position)
	return dist >= 8.0 and dist <= MINE_DIST


func _sort_mine_candidates(a: Dictionary, b: Dictionary) -> bool:
	return float(a["dist"]) < float(b["dist"])


## 找最近、旁边有可站立格、且确实走得到的金矿
func _find_mine_with_stand() -> Dictionary:
	var candidates: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if not (node is Node2D):
			continue
		var mine := node as Node2D
		# 已经有别的矿工在挖这座矿就跳过
		var w = mine.get("worker")
		if w != null and is_instance_valid(w) and w != self:
			continue
		var stand := _mine_stand_point(mine)
		if not _mine_stand_valid(mine, stand):
			continue
		candidates.append({
			"mine": mine,
			"stand": stand,
			"dist": global_position.distance_to(mine.global_position),
		})
	candidates.sort_custom(_sort_mine_candidates)
	var pf := _get_pathfinder()
	for cand in candidates:
		if pf == null or not pf.has_method("is_reachable"):
			return cand
		var stand_pos: Vector2 = cand["stand"]
		if pf.is_reachable(global_position, stand_pos):
			return cand
	return {}


func _start_mining(mine: Node2D, stand: Vector2) -> void:
	# 每座矿只允许一个矿工
	if mine.has_method("try_reserve") and not mine.try_reserve(self):
		return
	_release_mine_claim()
	_state = "mine"
	_mine_target = mine
	_mine_timer = 0.0
	_mine_approach_time = 0.0
	_attack_target = null
	_surrounding = false
	_suppress_auto_engage = true
	_walk_speed = SPEED
	_straight_move = false
	_target = stand
	_last_pos = global_position
	_stuck_time = 0.0
	_blocked_time = 0.0
	_repath(stand)


func _count_enemies_in_vision() -> int:
	var n := 0
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == team:
			continue
		if global_position.distance_to((other as Node2D).global_position) <= vision_range:
			n += 1
	return n


func _find_nearest_enemy(max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == team:
			continue
		var dist := global_position.distance_to((other as Node2D).global_position)
		if dist <= max_dist and dist < best_dist:
			best = other as Node2D
			best_dist = dist
	return best


## 没有在检查器里配置优先级行时，用一套默认行为：残血逃跑，否则见敌追击
func _ensure_default_behaviors() -> void:
	if not behaviors.is_empty():
		return
	var flee := HpUnitBehavior.new()
	flee.action = HpUnitBehavior.Action.FLEE
	flee.hp_below = 0.25
	flee.enemies_at_least = 1
	behaviors.append(flee)
	if can_mine:
		return
	var fight := HpUnitBehavior.new()
	fight.action = HpUnitBehavior.Action.ATTACK
	fight.enemies_at_least = 1
	behaviors.append(fight)


func _update_move(delta: float) -> void:
	# 视野内发现敌人就停下应战，除非这次移动来自 AI 的逃跑/前往指定地点
	if can_attack() and not _suppress_auto_engage:
		_auto_attack_timer -= delta
		if _auto_attack_timer <= 0.0:
			_auto_attack_timer = 0.15
			# 行军阶段只打近身的敌方"单位"：建筑不打断行军，远处的敌人也不理
			var enemy := _find_nearest_unit_enemy(encounter_radius)
			if enemy != null:
				attack(enemy)
				return

	if _follow_path(delta):
		_state = "idle"
		_straight_move = false
		_suppress_auto_engage = false
		# 带战略目标的士兵（敌方突袭兵）到达后直接开打
		if _objective_tower != null and is_instance_valid(_objective_tower):
			if attack(_objective_tower):
				return
		_play_idle()
		return
	_track_stuck(delta)

	# 被友军/墙体卡住时先重新规划绕开，连续几次都不行才放弃
	if linear_velocity.length() < 30.0:
		_blocked_time += delta
		if _blocked_time >= 2.5:
			_blocked_time = 0.0
			_stuck_retry += 1
			if _stuck_retry <= 3 and _target != null:
				_straight_move = false
				_repath(_target)
			else:
				_stuck_retry = 0
				stop_orders()
	else:
		_blocked_time = 0.0
		_stuck_retry = 0


func _update_enter(delta: float) -> void:
	if _enter_tower == null or not is_instance_valid(_enter_tower):
		_state = "idle"
		return
	if _enter_tower.is_full():
		_state = "idle"
		return

	if global_position.distance_to(_target) <= ENTER_DIST:
		if _enter_tower.store(self):
			return
		_state = "idle"
		return

	if _follow_path(delta):
		if global_position.distance_to(_enter_tower.global_position) <= 190.0 and _enter_tower.store(self):
			return
		_state = "idle"
		return
	_track_stuck(delta)


func _update_attack(delta: float) -> void:
	var target := _attack_target
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		_state = "idle"
		_attack_target = null
		_engaged = false
		_surrounding = false
		_surround_wait = 0.0
		# 打赢了：如果还有战略目标就继续行军
		if _objective_tower != null and is_instance_valid(_objective_tower):
			move_to(_objective_tower.global_position)
		return

	# 交战中继续按优先级检查：残血逃跑、更高优先级的待命/前往可以中断战斗
	_ai_timer -= delta
	if _ai_timer <= 0.0:
		_ai_timer = 0.2
		# 死斗中不跑优先级 AI，谁也打断不了这场战斗
		if not _engaged:
			_run_priority_ai()
			if _state != "attack":
				return

	if _attack_anim_left > 0.0:
		_attack_anim_left -= delta
		if _attack_anim_left <= 0.0:
			_play_idle()

	var target_pos := target.global_position
	var hit_r := _target_hit_radius(target)
	# 建筑按门口算：门口本身就是边缘上的一个点，不再减半径
	if target.has_method("get_entrance_position"):
		target_pos = target.get_entrance_position()
		hit_r = 0.0
	var to_target := target_pos - global_position
	var dist := to_target.length()
	# 建筑体积大：按"到边缘"的距离判射程，否则会被寻路的障碍外扩挡在射程外
	var reach := maxf(dist - hit_r, 0.0)

	# 只有站在同一层才能打：否则在崖下就能 A 到台上的建筑，永远不会去爬楼梯
	var same_level := true
	var lpf := _get_pathfinder()
	if lpf != null and lpf.has_method("is_high_pos"):
		same_level = lpf.is_high_pos(global_position) == lpf.is_high_pos(target_pos)

	var chase_goal := target_pos
	var chasing := reach > attack_range or not same_level
	if _surrounding:
		var slot := _approach_point(target_pos)
		if global_position.distance_to(slot) > SURROUND_SLOT_DIST:
			# 没到包围位：在射程内也先绕一下，但最多绕 SURROUND_WAIT_LIMIT 秒
			if reach <= attack_range and same_level:
				_surround_wait += delta
			else:
				_surround_wait = 0.0
			if _surround_wait < SURROUND_WAIT_LIMIT:
				chase_goal = slot
				chasing = true
		else:
			_surround_wait = 0.0
	else:
		_surround_wait = 0.0

	if chasing:
		_chase_timer -= delta
		if _chase_timer <= 0.0:
			_chase_timer = 0.45
			_target = chase_goal
			_repath(_target)
		# 路径走到尽头仍够不着（目标被寻路当成障碍），最后一小段直接贴上去，
		# 由物理碰撞把单位挡在墙外
		_face(to_target.x)
		if not _follow_path(delta):
			_track_stuck(delta)
		return

	linear_velocity = linear_velocity.move_toward(Vector2.ZERO, ATTACK_BRAKE * delta)
	_face(to_target.x)
	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_attack_timer = attack_cooldown
		_attack_anim_left = ATTACK_ANIM_TIME
		_play_attack()
		if projectile_scene != null:
			_shoot_projectile(target)
		elif target.has_method("take_damage"):
			target.take_damage(attack_damage)
	if _attack_anim_left <= 0.0:
		_play_idle()


func _update_mine(delta: float) -> void:
	var mine := _mine_target
	if mine == null or not is_instance_valid(mine) or not mine.is_inside_tree():
		_clear_mining()
		_state = "idle"
		return

	# 优先级高于挖矿的行为（例如残血逃跑）可以中断
	_ai_timer -= delta
	if _ai_timer <= 0.0:
		_ai_timer = 0.2
		_run_priority_ai()
		if _state != "mine":
			return

	var to_mine := mine.global_position - global_position
	var dist := to_mine.length()
	if dist > MINE_DIST:
		_mine_approach_time = 0.0
		if _follow_path(delta):
			_clear_mining()
			_state = "idle"
			return
		_track_stuck(delta)
		if linear_velocity.length() < 30.0:
			_blocked_time += delta
			if _blocked_time >= 2.5:
				_clear_mining()
				_state = "idle"
				return
		else:
			_blocked_time = 0.0
		return

	# 进入可挖范围后继续贴近矿堆，避免站在离矿很远的地方挖
	if dist > MINE_WORK_DIST:
		var outward: Vector2 = mine.get_meta("outward", Vector2.DOWN)
		var work_point := mine.global_position + outward * MINE_WORK_DIST
		var to_work := work_point - global_position
		_mine_approach_time += delta
		if to_work.length() > 16.0 and _mine_approach_time < 1.2:
			var dir := to_work.normalized()
			var desired := dir * minf(_walk_speed, to_work.length() * 6.0)
			linear_velocity = linear_velocity.move_toward(desired, ACCEL * delta)
			_face(to_mine.x)
			_play_run()
			return

	linear_velocity = linear_velocity.move_toward(Vector2.ZERO, IDLE_BRAKE * delta)
	_face(to_mine.x)
	_play_mine()
	# 到达矿边：开始按秒持续产金（矿不枯竭）
	_set_mine_earning(true)
	_mine_timer += delta
	if _mine_timer >= mine_duration:
		_mine_timer = 0.0


## 放开对金矿的占用
func _release_mine_claim() -> void:
	if _mine_target != null and is_instance_valid(_mine_target) and _mine_target.has_method("release_worker"):
		_mine_target.release_worker(self)


## 当前这块矿的每秒产出
func _mine_rate() -> float:
	if _mine_target != null and is_instance_valid(_mine_target):
		var r = _mine_target.get("gold_per_second")
		if r != null and float(r) > 0.0:
			return float(r)
	return 3.0


## 开关"在矿上持续产金"
func _set_mine_earning(on: bool) -> void:
	if on == _mine_earning:
		return
	_mine_earning = on
	var eco := get_tree().get_first_node_in_group("economy")
	if eco == null:
		return
	if _mine_income_key == "":
		_mine_income_key = "mine_%d" % get_instance_id()
	if on:
		eco.set_income(team, _mine_income_key, _mine_rate())
	else:
		eco.clear_income(team, _mine_income_key)


func _shoot_projectile(target: Node2D) -> void:
	var arrow := projectile_scene.instantiate()
	get_parent().add_child(arrow)
	arrow.global_position = global_position
	arrow.launch(team, target, attack_damage)


# ---------- 移动与避让 ----------

func _repath(goal: Vector2) -> void:
	goal = _clamp_to_map(goal)
	var blockers: Array[Vector2] = []
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		# 普通追击时目标不挡路；包围走位时把目标当障碍，避免从它身上直接挤过去
		if other == _attack_target and not _surrounding:
			continue
		# 同队正在移动的单位不作为静态障碍，避免多人抢楼梯时互相把路堵死
		var other_team = other.get("team")
		# 行军时不和同胞碰撞，那就不该把他们当障碍。
		# 否则几个兵挤在一起会把整段路的格子全禁用，导致寻路失败并退化成直线
		if ignore_friendly_while_moving and other_team != null and int(other_team) == team:
			continue
		if other_team != null and int(other_team) == team \
				and other.has_method("is_move_ordered") and other.is_move_ordered():
			continue
		var o := other as Node2D
		if global_position.distance_to(o.global_position) <= 320.0:
			blockers.append(o.global_position)

	var pathfinder := _get_pathfinder()
	if pathfinder != null:
		_path = pathfinder.find_path(global_position, goal, blockers, team != 0)
	else:
		_path = PackedVector2Array([goal])
	if not _path.is_empty():
		# 目标点在障碍里时，停在最后一个安全路点
		_target = _path[_path.size() - 1]
	_path_index = 0
	_last_pos = global_position
	_stuck_time = 0.0
	_skip_reached_points()


func _get_pathfinder() -> Node:
	if _pathfinder == null or not is_instance_valid(_pathfinder):
		_pathfinder = get_tree().get_first_node_in_group("pathfinder")
	return _pathfinder


## 把目标点夹在地图内，防止被 AI 的逃跑/寻路兜底带出边界
func _clamp_to_map(pos: Vector2) -> Vector2:
	var pf := _get_pathfinder()
	if pf != null and pf.has_method("clamp_to_map"):
		return pf.clamp_to_map(pos)
	return pos


func is_move_ordered() -> bool:
	return _state == "move"


## 接近楼梯时忽略单位间碰撞并专注沿路径走，离开后恢复
func _update_stair_mode() -> void:
	var moving := _state == "move" or _state == "enter" or _state == "attack" or _state == "mine"
	var pf := _get_pathfinder()
	var near := false
	if moving and pf != null and pf.has_method("is_near_stair"):
		near = pf.is_near_stair(global_position)
	# 行军中也当作“宽松”状态：不与同胞碰撞，避免堵路
	if ignore_friendly_while_moving and _state == "move" and not _engaged:
		near = true
	if near == _stair_mode:
		return
	_stair_mode = near
	if near:
		collision_layer = 0
		collision_mask = _base_mask & ~_base_layer
	else:
		collision_layer = _base_layer
		collision_mask = _base_mask


## 站在高台顶面的单位画在前景草地之上，不会被“卡地里”；楼梯格仍在前景下面
func _update_depth() -> void:
	var pf := _get_pathfinder()
	var exposed := false
	if pf != null and pf.has_method("is_exposed_high"):
		exposed = pf.is_exposed_high(global_position)
	if exposed == _exposed_high:
		return
	_exposed_high = exposed
	z_index = 2 if exposed else 0


func _track_stuck(delta: float) -> void:
	if _straight_move:
		return
	var moved := global_position.distance_to(_last_pos)
	if moved < 2.0:
		_stuck_time += delta
		if _stuck_time >= STUCK_TIME:
			_stuck_time = 0.0
			_repath(_target)
	else:
		_stuck_time = 0.0
	_last_pos = global_position


func _skip_reached_points() -> void:
	while _path_index < _path.size() and global_position.distance_to(_path[_path_index]) <= WAYPOINT_DIST:
		_path_index += 1


## 返回 true 表示已到达最终目标
func _follow_path(delta: float) -> bool:
	_skip_reached_points()
	var goal := _target
	if _path_index < _path.size():
		goal = _path[_path_index]

	var offset := goal - global_position
	var at_end := _path_index >= _path.size()
	if at_end and offset.length() <= ARRIVE_DIST:
		return true
	if offset.length() <= 0.1:
		return at_end

	var dir := offset.normalized()
	if _straight_move and _friendly_blocking(dir):
		# 前面已经有人了就停住，让后面出来的兵自然挤在旁边
		linear_velocity = linear_velocity.move_toward(Vector2.ZERO, IDLE_BRAKE * delta)
		_play_idle()
		return false
	if not _straight_move and not _stair_mode:
		dir = _avoid_dir(dir)
	var move_speed := _walk_speed
	var pf := _get_pathfinder()
	# 小径正常、草地 -35%、水面 -80%；敌方在高台上不受草地减速
	if pf != null and pf.has_method("terrain_speed_factor"):
		move_speed *= pf.terrain_speed_factor(global_position, team != 0)
	elif pf != null and pf.has_method("is_water") and pf.is_water(global_position):
		move_speed *= WATER_SPEED_FACTOR
	var desired := dir * move_speed
	var accel := ACCEL
	if at_end:
		# 接近终点时减速，避免刚体带着速度冲过头
		desired = dir * minf(move_speed, offset.length() * 7.0)
		accel = 4200.0
	linear_velocity = linear_velocity.move_toward(desired, accel * delta)
	_face(offset.x)
	_play_run()
	return false


## 诊断：只打印“有任务但几乎不动”的单位，看它手上到底有没有路径
func _debug_motion(delta: float) -> void:
	if not debug_motion:
		return
	_dbg_timer -= delta
	if _dbg_timer > 0.0:
		return
	_dbg_timer = 2.0
	if _state != "move" and _state != "attack":
		return
	if linear_velocity.length() > 8.0:
		return
	var pf := _get_pathfinder()
	var hi := false
	if pf != null and pf.has_method("is_high_pos"):
		hi = pf.is_high_pos(global_position)
	print("[m] ", name, " st=", _state, " path=", _path_index, "/", _path.size(),
		" tgt=", _target.round(), " pos=", global_position.round(),
		" high=", hi, " engaged=", _engaged, " vel=", snappedf(linear_velocity.length(), 0.1))


## 出塔直线行走时，判断前方是否已有同队伍单位挡路
func _friendly_blocking(dir: Vector2) -> bool:
	# 行军时已经不和同胞碰撞了，再判断挡路只会让人永远停下
	if ignore_friendly_while_moving:
		return false
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) != team:
			continue
		var to: Vector2 = (other as Node2D).global_position - global_position
		var dist := to.length()
		if dist <= 0.01 or dist > CROWD_STOP_DIST:
			continue
		if dir.dot(to / dist) > 0.25:
			return true
	return false


func _avoid_dir(dir: Vector2) -> Vector2:
	var away := Vector2.ZERO
	var side_sum := Vector2.ZERO

	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		# 不和同胞碰撞时，也不用因为同胞而改变方向，否则会被挤进墙里
		if ignore_friendly_while_moving:
			var ot = other.get("team")
			if ot != null and int(ot) == team:
				continue
		var delta_pos: Vector2 = (other as Node2D).global_position - global_position
		var dist := delta_pos.length()
		if dist <= 0.01 or dist >= AVOID_RADIUS:
			continue
		var strength := 1.0 - dist / AVOID_RADIUS
		away += (-delta_pos / dist) * strength

		var forward_dot := dir.dot(delta_pos / dist)
		if forward_dot > 0.45:
			var side := Vector2(-dir.y, dir.x)
			if side.dot(delta_pos) > 0.0:
				side = -side
			if absf(side.dot(delta_pos)) < 0.5:
				side = Vector2(-dir.y, dir.x) if (int(get_instance_id()) & 1) == 0 else Vector2(dir.y, -dir.x)
			side_sum += side * strength * forward_dot

	var steer := dir + away * AVOID_WEIGHT + side_sum * 0.55
	if steer.length() < 0.01:
		return dir
	return steer.normalized()


# ---------- 水面与脚步特效 ----------

func _update_water_visual(delta: float) -> void:
	var pf := _get_pathfinder()
	var in_water: bool = pf != null and pf.has_method("is_water") \
		and bool(pf.is_water(global_position))
	if in_water != _in_water:
		_in_water = in_water
		_sink_material.set_shader_parameter("clip_y",
			WATER_CLIP_LOCAL_Y if in_water else 1000.0)
	var target := _sprite_base_position
	if _in_water:
		target.y += WATER_SINK
	var weight := 1.0 - exp(-12.0 * delta)
	_sprite.position = _sprite.position.lerp(target, weight)
	if _sprite.position.distance_to(target) < 0.2:
		_sprite.position = target


func _update_walk_fx(delta: float) -> void:
	if linear_velocity.length() <= 50.0:
		_walk_fx_timer = 0.0
		return
	var pf := _get_pathfinder()
	if pf == null:
		return
	var water: bool = pf.has_method("is_water") and bool(pf.is_water(global_position))
	var grass := false
	if not water:
		grass = pf.has_method("is_grass") and bool(pf.is_grass(global_position))
	if not water and not grass:
		_walk_fx_timer = 0.0
		return
	_walk_fx_timer -= delta
	if _walk_fx_timer > 0.0:
		return
	_walk_fx_timer = randf_range(0.12, 0.20) if water else randf_range(0.10, 0.17)
	_spawn_walk_fx(water)


func _spawn_walk_fx(in_water: bool) -> void:
	if in_water:
		_spawn_water_ripple()
		return
	var fx := AnimatedSprite2D.new()
	fx.sprite_frames = _get_dust_frames()
	fx.animation = "fx"
	fx.z_index = 1
	fx.scale = Vector2.ONE * randf_range(0.75, 1.05)
	fx.flip_h = randf() < 0.5
	fx.add_to_group("walk_fx")
	get_parent().add_child(fx)
	fx.global_position = global_position + _walk_fx_offset()
	fx.animation_finished.connect(func() -> void:
		if not is_instance_valid(fx):
			return
		var tween := fx.create_tween()
		tween.tween_property(fx, "modulate:a", 0.0, 0.16)
		tween.finished.connect(fx.queue_free)
	)
	fx.play("fx")


## 涟漪用一个水花帧不断放大并淡出，形成向外扩散的效果
func _spawn_water_ripple() -> void:
	var fx := Sprite2D.new()
	fx.texture = _get_ripple_texture()
	fx.z_index = 1
	fx.flip_h = randf() < 0.5
	fx.scale = Vector2.ONE * randf_range(0.16, 0.22)
	fx.modulate = Color(0.82, 1.0, 1.0, 0.9)
	fx.add_to_group("walk_fx")
	get_parent().add_child(fx)
	fx.global_position = global_position + _walk_fx_offset()
	var duration := randf_range(0.55, 0.75)
	var end_scale := randf_range(0.5, 0.72)
	var tween := fx.create_tween()
	tween.set_parallel(true)
	tween.tween_property(fx, "scale", Vector2.ONE * end_scale, duration)
	tween.tween_property(fx, "modulate:a", 0.0, duration)
	tween.set_parallel(false)
	tween.tween_callback(fx.queue_free)


func _walk_fx_offset() -> Vector2:
	var dir := linear_velocity.normalized()
	var side := Vector2(-dir.y, dir.x)
	var offset := -dir * randf_range(2.0, 12.0) + side * randf_range(-10.0, 10.0)
	return offset + Vector2(randf_range(-6.0, 6.0), randf_range(14.0, 24.0))


static func _build_effect_frames(texture: Texture2D, frame_size: Vector2i,
		indices: Array, fps: float) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.add_animation("fx")
	frames.set_animation_speed("fx", fps)
	frames.set_animation_loop("fx", false)
	for i in indices:
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(int(i) * frame_size.x, 0, frame_size.x, frame_size.y)
		frames.add_frame("fx", atlas)
	return frames


func _get_dust_frames() -> SpriteFrames:
	if _dust_frames == null:
		# Dust_01 后几帧是小颗粒，适合走路扬尘
		_dust_frames = _build_effect_frames(DUST_TEXTURE, Vector2i(64, 64),
			[4, 5, 6, 7], 13.0)
	return _dust_frames


func _get_ripple_texture() -> AtlasTexture:
	if _ripple_texture == null:
		_ripple_texture = AtlasTexture.new()
		_ripple_texture.atlas = WATER_SPLASH_TEXTURE
		_ripple_texture.region = Rect2(2 * 192, 0, 192, 192)
	return _ripple_texture


# ---------- 动画 ----------

func _face(dx: float) -> void:
	if absf(dx) < 0.01:
		return
	_sprite.flip_h = dx < 0.0      # 原图朝右，向左走才翻转


func _play_idle() -> void:
	if String(_sprite.animation) != idle_animation or not _sprite.is_playing():
		_sprite.play(idle_animation)


func _play_run() -> void:
	if String(_sprite.animation) != run_animation or not _sprite.is_playing():
		_sprite.play(run_animation)


func _play_attack() -> void:
	if attack_animation != "":
		_sprite.play(attack_animation)


func _play_mine() -> void:
	if mine_animation == "":
		return
	if String(_sprite.animation) != mine_animation or not _sprite.is_playing():
		_sprite.play(mine_animation)


# ---------- 其它 ----------

func _die() -> void:
	_state = "dead"
	remove_from_group("units")
	remove_from_group("selectable")
	queue_free()


func _draw() -> void:
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var line_width := 2.0 / maxf(zoom, 0.001)
	var pf := _get_pathfinder()
	var on_high: bool = pf != null and pf.has_method("is_exposed_high") \
		and bool(pf.is_exposed_high(global_position))

	if show_attack_range:
		var outline := Color(0.35, 0.65, 1.0, 0.75)
		var fill := Color(0.25, 0.55, 1.0, 0.06)
		if on_high:
			draw_circle(ring_offset, attack_range, fill)
			draw_arc(ring_offset, attack_range, 0.0, TAU, 96, outline, line_width)
		else:
			_draw_clipped_circle(pf, ring_offset, attack_range, outline, fill, line_width, 96)

	if is_selected and ring_enabled:
		var green := Color(0.35, 1.0, 0.45)
		if on_high:
			draw_arc(ring_offset, ring_radius, 0.0, TAU, 40, green, line_width)
		else:
			_draw_clipped_circle(pf, ring_offset, ring_radius, green, Color(0, 0, 0, 0), line_width, 40)


## 地面单位的圈画到高台顶面/墙面上时断开，呈现被高台挡住的效果
func _draw_clipped_circle(pf: Node, center: Vector2, radius: float, outline: Color, \
		fill: Color, width: float, segments: int) -> void:
	if pf == null or not pf.has_method("is_elevated_terrain"):
		if fill.a > 0.0:
			draw_circle(center, radius, fill)
		draw_arc(center, radius, 0.0, TAU, segments, outline, width)
		return
	var points: Array[Vector2] = []
	var shown: Array[bool] = []
	var step := TAU / float(segments)
	for i in segments:
		var local := center + Vector2.from_angle(step * float(i)) * radius
		points.append(local)
		var elevated: bool = pf.is_elevated_terrain(global_position + local)
		shown.append(not elevated)

	# 半透明范围填充也只铺在可见扇区上
	if fill.a > 0.0:
		var i := 0
		while i < segments:
			if not shown[i]:
				i += 1
				continue
			var poly := PackedVector2Array([center])
			while i < segments and shown[i]:
				poly.append(points[i])
				i += 1
			if poly.size() >= 3:
				draw_colored_polygon(poly, fill)

	for i in segments:
		var j := (i + 1) % segments
		if shown[i] and shown[j]:
			draw_line(points[i], points[j], outline, width)
