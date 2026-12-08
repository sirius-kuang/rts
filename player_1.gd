extends RigidBody2D
## 通用士兵：A* 寻路移动、单位间避让、攻击、进塔。
## 使用 RigidBody2D，碰撞时由物理引擎按质量交换动量，可以推动其他单位。

const SPEED := 300.0
const ACCEL := 1600.0
const IDLE_BRAKE := 900.0
const ATTACK_BRAKE := 2200.0
const RELEASE_WALK_SPEED := 110.0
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
## 贴近到攻击目标这个距离内就不再朝它推，避免把敌人一路顶走
const NO_PUSH_DIST := 88.0
## 受到攻击后记住“正在挨打”的时间
const DAMAGE_MEMORY_TIME := 5.0
## 敌方矿工看到能打人的敌方部队靠到这么近就会逃跑；敌方矿工靠近则不会
const MINE_THREAT_RADIUS := 240.0
## 矿工被吓跑时一口气逃多远
const MINE_FLEE_DISTANCE := 280.0
## 矿工离金矿中心多近可以开始挖
const MINE_DIST := 160.0
## 最终贴近矿堆的工作距离
const MINE_WORK_DIST := 66.0
## 赶路时这么久没有明显净位移就放弃当前矿
const MINE_PROGRESS_WINDOW := 3.0
const MINE_PROGRESS_MIN := 40.0
## 卡住过的矿暂时不再尝试的时间
const MINE_IGNORE_TIME := 10.0
## 近战打建筑时，贴到碰撞盒边缘这个距离内才开始挥刀
const BUILDING_MELEE_CONTACT := 30.0
## 离建筑多近时放弃寻路直接朝建筑走，让物理碰撞把兵停在墙边
const BUILDING_APPROACH_RANGE := 260.0
## 围攻建筑时，默认按这个半径在建筑周围分站位
const BUILDING_SLOT_MIN_RADIUS := 40.0
## 包围位比攻击距离略近一点，保证到位后够得着
const BUILDING_SLOT_RANGE_MARGIN := 10.0
## 离塔身表面这么近时，不再绕向包围位，直接朝塔身压上去
const BUILDING_PRESS_DIST := 120.0
## 边移动边攻击时的移速比例
const MOVING_ATTACK_SPEED_FACTOR := 1.0 / 3.0
## 正在拆建筑时，附近这个距离内出现敌人就先回头迎战
const DISTURB_RADIUS := 240.0
## 走向包围位这么久仍未靠近，就放弃绕圈直接压上去
const SURROUND_STALL_LIMIT := 3.0
## 一次位移至少缩短这么多距离，才算在接近包围位
const SURROUND_PROGRESS_EPS := 8.0
## 矿工围绕金矿的默认站位数量
const MINE_SLOT_COUNT := 12
## 矿工走到离自己圈位这么近就算到位
const MINE_WORK_ARRIVE_DIST := 24.0
## 从可挖范围走向自己圈位的最长时间，超时就地开挖
const MINE_APPROACH_TIME := 1.2
## 残血敌人低于这个比例时优先冲锋收割，而不是继续逃跑
const FINISH_HP_RATIO := 0.35
## 收割目标的最大搜索距离
const FINISH_RANGE := 320.0
## 交战中切换去收割的距离：残血目标就在身边才值得放弃当前目标
const FINISH_SWITCH_DIST := 180.0
## 选攻击目标时血量的权重：越残血越优先，但最多相当于拉近这么多距离
const TARGET_HP_WEIGHT := 120.0
## 目标正在逃跑时的追击加速：否则同速单位永远追不上，只会一直跟跑
const CHASE_SPEED_FACTOR := 1.15
## 自动追击时，这么久没能缩短与目标的距离就放弃（目标在逃跑，追不上）
const CHASE_GIVEUP_TIME := 0.8
## 单次自动追击最多离开交战起点这么远，防止被残血敌人一路引进包围圈
const CHASE_LEASH := 440.0
## 与目标的距离至少缩短这么多，才算追击有进展
const CHASE_PROGRESS_EPS := 20.0
## 放弃追击后，这段时间内不再自动把同一个目标捡回来追
const CHASE_IGNORE_TIME := 3.0
## 同一帧最多真正计算几条路径；多选右键时把 A* 分摊到后续几帧，避免卡顿
const MAX_PATHS_PER_FRAME := 2
## 前方这么近有停下或正在干活的友军时，不再硬挤，改为重新寻路绕行
const FRIEND_IN_WAY_DIST := 64.0
## 友军位于前进方向这个点积范围内才算挡路
const FRIEND_IN_WAY_DOT := 0.45
## 被友军挡住后的重新寻路间隔
const FRIEND_REPATH_INTERVAL := 0.3
## 友军一直不让路超过这么久，就不再死等，直接挤过去
const FRIEND_BLOCK_GIVEUP := 1.2
## 贴身推挤：离得这么近就带动前面的友军一起走，保证谁都能被推动
const PUSH_CONTACT_DIST := 46.0
## 被推友军获得的前进速度 = 推人者速度 × 这个比例
const PUSH_ASSIST_SPEED_RATIO := 0.7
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
## 视野范围：发现敌人后会追击
@export var vision_range := 432.0
## 远程单位可以边移动边攻击；边打边走时移速降为 1/3
@export var attack_while_moving := false
## AI 优先级行为：数组靠前的先判断，条件满足即执行
@export var behaviors: Array[UnitBehavior] = []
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
var _surrounding := false
var _surround_angle := 0.0
var _surround_radius := 0.0
## 包围圈的圆心：建筑用碰撞盒中心，普通目标用目标位置
var _surround_anchor := Vector2.ZERO
## 走向包围位却长时间没有靠近时，放弃绕圈直接压上去
var _surround_best_dist := INF
var _surround_stall := 0.0
## 贴身压塔时原地顶墙的计时；顶太久就暂时改用 A* 绕行，避免卡在塔和地块之间
var _press_stall := 0.0
var _press_cooldown := 0.0
var _attack_timer := 0.0
var _attack_anim_left := 0.0
var _chase_timer := 0.0
## 自动追击的起点、最近距离和停滞时间：追不上就撤回去，避免被引进包围圈
var _chase_origin := Vector2.ZERO
var _chase_best_dist := INF
var _chase_stall := 0.0
## 追击逃跑目标时是否可以直接直线追（直线被挡时回退到 A*）
var _direct_chase := false
var _direct_timer := 0.0
## 站在水里待命时，自动走上岸的冷却，避免反复触发
var _water_escape_cd := 0.0
## 刚放弃追击的目标，短时间内不再自动追它
var _ignored_target: Node2D = null
var _ignored_timer := 0.0
## 本次攻击是玩家手动指定的：手动追击不受距离/停滞限制
var _manual_attack := false
## 寻路请求延迟到后续帧计算，避免多个单位同一帧一起算 A*
var _repath_pending := false
var _repath_goal := Vector2.ZERO
static var _path_frame := -1
static var _path_count := 0
## 碰撞圆中心相对节点原点的偏移：寻路和转向以碰撞圆为准，避免贴墙时被卡住
var _move_center := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _stuck_time := 0.0
var _walk_speed := SPEED
var _straight_move := false
var _auto_attack_timer := 0.0
## 边走边打时锁定的敌人；有目标时移速降为 1/3
var _move_fire_target: Node2D = null
## 被友军挡住后，距离下一次重新寻路的倒计时
var _friend_repath_timer := 0.0
## 上一次避让后的行进方向，用于平滑转向、避免左右摇摆
var _steer_dir := Vector2.ZERO
## 最近一次受到攻击后的剩余记忆时间
var _recent_damage_timer := 0.0
## 被友军挡住已经持续了多久
var _friend_block_time := 0.0
## 被友军堵住动不了超过这个时间就停下，不再硬挤
var _blocked_time := 0.0
## 交战中收到新的移动指令后，本次寻路不再自动接敌，保证能撤出来
var _suppress_auto_engage := false
## 玩家手动下过命令：命令执行完之前不跑默认 AI（尤其是残血逃跑）
var _manual_control := false
## 玩家手动放置到某个位置后，不再自动跑去挖矿
var _hold_position := false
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
## 围绕金矿分到的站位；多个矿工会自动错开，不会挤在同一点
var _mine_work_point := Vector2.ZERO
var _mine_timer := 0.0
var _mine_approach_time := 0.0
## 正在赶去的矿太久没有净位移就换一座，避免卡在拐角/人群里原地抖
var _mine_progress_timer := 0.0
var _mine_last_pos := Vector2.ZERO
## 卡住过的矿在这段时间内不再尝试
var _ignored_mine: Node2D = null
var _mine_ignore_timer := 0.0
var _sprite_base_position := Vector2.ZERO
var _sink_material: ShaderMaterial
var _in_water := false
var _walk_fx_timer := 0.0

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _health_bar = get_node_or_null("HealthBar")


func _ready() -> void:
	hp = max_hp
	_update_health_bar()
	if _health_bar != null and _health_bar.has_method("set_team_color"):
		_health_bar.set_team_color(team)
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
	var shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape != null:
		_move_center = shape.position
	_sink_material = ShaderMaterial.new()
	_sink_material.shader = WATER_SINK_SHADER
	_sprite.material = _sink_material
	_ensure_default_behaviors()


# ---------- 外部命令 ----------

func _clear_mining() -> void:
	_mine_target = null
	_mine_work_point = Vector2.ZERO
	_mine_timer = 0.0
	_mine_approach_time = 0.0
	_mine_progress_timer = 0.0


func move_to(world_pos: Vector2) -> void:
	_clear_mining()
	# 落点不要停在水里：点到水面时自动吸附到最近的岸上
	var move_pf := _get_pathfinder()
	if move_pf != null and move_pf.has_method("nearest_dry_point"):
		world_pos = move_pf.call("nearest_dry_point", world_pos)
	# 正在交战时给的新移动指令 = 脱离战斗，本次寻路途中不再自动接敌
	if _state == "attack":
		_suppress_auto_engage = true
	elif _state != "move":
		_suppress_auto_engage = false

	_state = "move"
	_enter_tower = null
	_attack_target = null
	_move_fire_target = null
	_surrounding = false
	_target = world_pos
	_walk_speed = SPEED
	_straight_move = false
	_last_pos = global_position
	_stuck_time = 0.0
	_auto_attack_timer = 0.0
	_blocked_time = 0.0
	_friend_block_time = 0.0
	_repath(world_pos)


## 记录供 MOVE_TO 优先级使用的指定地点（右键移动时由 selection.gd 调用）
func set_ai_destination(world_pos: Vector2) -> void:
	_ai_destination = world_pos
	_has_ai_destination = true


## 玩家手动下令后调用：命令完成（到达/目标死亡）前不执行默认逃跑等行为
func set_manual_control() -> void:
	_manual_control = true


## 玩家手动把单位放到某处：之后不要再自动寻路去挖矿
func hold_position() -> void:
	_hold_position = true


## 从塔里慢慢直线走出，出塔和训练出塔都用这个
func walk_out(world_pos: Vector2) -> void:
	_clear_mining()
	_repath_pending = false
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
	if tower == null or not is_instance_valid(tower):
		return
	# 中立塔没被打空、或被别的阵营占着，进不去
	if tower.has_method("can_be_entered_by") \
			and not bool(tower.call("can_be_entered_by", team)):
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


## 塔楼放出来追击的剑士：战斗结束后回报塔楼
func _return_to_tower_if_ordered() -> bool:
	if not has_meta("return_tower"):
		return false
	var tower = get_meta("return_tower")
	remove_meta("return_tower")
	if tower is Node2D and is_instance_valid(tower):
		enter_tower(tower)
		return true
	return false


func attack(target: Node2D, manual := false) -> bool:
	if not can_attack() or target == null or not is_instance_valid(target):
		return false
	var target_team = target.get("team")
	if target_team != null:
		if int(target_team) == team:
			return false
		# 中立建筑默认不能攻击；还没拆掉的中立塔楼可以打
		if int(target_team) < 0 and not (target.has_method("can_be_attacked_by")
				and bool(target.call("can_be_attacked_by", team))):
			return false
	# 刚放弃追击的目标有冷却，避免 AI 下一轮决策又把它捡回来一路追
	if not manual and _is_ignored(target):
		return false
	# 远到按追击上限半路就会放弃的目标干脆不接，免得来回折返
	if not manual \
			and global_position.distance_to(target.global_position) > CHASE_LEASH + attack_range:
		return false
	# 已经在打同一个目标：AI 每次决策都会重复下发攻击指令，
	# 重复走一遍会把攻击冷却清零，弓箭手就会连续快速射击
	if _state == "attack" and _attack_target == target:
		_manual_attack = _manual_attack or manual
		return true
	var was_attacking := _state == "attack"
	_clear_mining()
	_state = "attack"
	_attack_target = target
	_move_fire_target = null
	_enter_tower = null
	_walk_speed = SPEED
	_straight_move = false
	# 切换目标时也保留剩余冷却，防止靠反复换目标绕过攻击间隔
	if not was_attacking:
		_attack_timer = 0.0
	_chase_timer = 0.0
	_chase_origin = global_position
	_chase_best_dist = INF
	_chase_stall = 0.0
	_friend_block_time = 0.0
	_manual_attack = manual
	_surround_best_dist = INF
	_surround_stall = 0.0
	if target.has_method("get_surface_distance") and projectile_scene == null:
		# 近战拆塔：每个单位按自己的角度分一个包围位，从不同方向压上去，
		# 否则所有人会沿同一条直线挤在一起
		_surrounding = true
		_surround_anchor = target.global_position
		if target.has_method("get_approach_anchor"):
			_surround_anchor = target.call("get_approach_anchor")
		# 连续角度：在已有包围角之间挑最大空档，不限定固定方向
		_surround_angle = _pick_surround_angle(_surround_anchor)
		var reach := 0.0
		if target.has_method("get_hit_radius"):
			reach = float(target.call("get_hit_radius"))
		_surround_radius = maxf(
			attack_range - BUILDING_SLOT_RANGE_MARGIN + reach, BUILDING_SLOT_MIN_RADIUS)
		if target.has_method("get_approach_radius"):
			_surround_radius = maxf(_surround_radius, float(target.call("get_approach_radius")))
		_target = _approach_point(target.global_position)
	else:
		_surrounding = false
		_surround_anchor = target.global_position
		_target = target.global_position
	_last_pos = global_position
	_stuck_time = 0.0
	_repath(_target)
	return true


## 多单位围攻：先走到目标周围指定角度的包围位，再从那个方向进攻
func attack_surround(target: Node2D, angle: float, radius: float, manual := false) -> bool:
	if not attack(target, manual):
		return false
	_surrounding = true
	_surround_angle = angle
	_surround_radius = radius
	_target = _approach_point(target.global_position)
	_repath(_target)
	return true


func _approach_point(target_pos: Vector2) -> Vector2:
	if not _surrounding:
		return target_pos
	var center := target_pos
	if _surround_anchor != Vector2.ZERO:
		center = _surround_anchor
	var slot := center + Vector2.from_angle(_surround_angle) * _surround_radius
	# 包围位可能落在石头/塔的阻挡格里。沿包围圈左右找最近的可站角度，
	# 直接跳到别的可走格会离目标太远，包围逻辑会来回摆动
	var pf := _get_pathfinder()
	if pf == null or not pf.has_method("is_walkable_point"):
		return slot
	if pf.is_walkable_point(slot):
		return slot
	for step in range(1, 13):
		var offset := PI / 12.0 * float(step)
		for angle in [_surround_angle + offset, _surround_angle - offset]:
			var p := center + Vector2.from_angle(angle) * _surround_radius
			if pf.is_walkable_point(p):
				return p
	return target_pos


## 攻城包围角：只在朝向自己的一侧半圈里找最大的空档，形成扇形包围，
## 不搞固定方向；避免为了站位绕到塔对面
func _pick_surround_angle(anchor: Vector2) -> float:
	var to_self := global_position - anchor
	var base := to_self.angle() if to_self.length() > 1.0 else 0.0
	var half := PI * 0.5
	var diffs: Array[float] = []
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D) or not is_instance_valid(other):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) != team:
			continue
		if other.get("_attack_target") != _attack_target:
			continue
		if not bool(other.get("_surrounding")):
			continue
		var d := angle_difference(base, float(other.get("_surround_angle")))
		if absf(d) <= half:
			diffs.append(d)
	if diffs.is_empty():
		return base
	diffs.sort()
	diffs.append(half)
	var best_gap := -1.0
	var best_offset := 0.0
	var prev := -half
	for d in diffs:
		var gap := d - prev
		if gap > best_gap:
			best_gap = gap
			best_offset = (prev + d) * 0.5
		prev = d
	return fposmod(base + best_offset, TAU)


func can_attack() -> bool:
	return attack_animation != "" and attack_damage > 0.0


func stop_orders() -> void:
	_clear_mining()
	_repath_pending = false
	_suppress_auto_engage = false
	_manual_control = false
	_state = "idle"
	_enter_tower = null
	_attack_target = null
	_move_fire_target = null
	_surrounding = false
	_has_ai_destination = false
	_path = PackedVector2Array()
	linear_velocity = Vector2.ZERO
	_walk_speed = SPEED
	_straight_move = false
	_last_pos = global_position
	_stuck_time = 0.0
	_blocked_time = 0.0


func take_damage(amount: float, _attacker: Node = null) -> void:
	hp -= amount
	_recent_damage_timer = DAMAGE_MEMORY_TIME
	_update_health_bar()
	if hp <= 0.0:
		_die()


## 把当前血量同步到头顶血条。血条是可选的，没有这个子节点就跳过。
func _update_health_bar() -> void:
	if _health_bar != null:
		_health_bar.set_health(hp, max_hp)


# ---------- 主循环 ----------

func _physics_process(delta: float) -> void:
	if _state == "dead":
		return
	if _ignored_timer > 0.0:
		_ignored_timer -= delta
		if _ignored_timer <= 0.0:
			_ignored_target = null
	if _mine_ignore_timer > 0.0:
		_mine_ignore_timer -= delta
		if _mine_ignore_timer <= 0.0:
			_ignored_mine = null
	if _recent_damage_timer > 0.0:
		_recent_damage_timer -= delta
	_process_pending_path()
	_update_stair_mode()
	_update_depth()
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
	# 回到 idle 说明手头的手动命令已经结束，恢复默认 AI
	if _state == "idle":
		_manual_control = false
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
	# 建筑靠物理碰撞挡住兵，不需要这层“别把目标顶走”的减速
	if target.has_method("get_surface_distance"):
		return
	var to_target := target.global_position - global_position
	var dist := to_target.length()
	# 只有真正贴身时才消去朝向目标的推力。阻尼距离必须比攻击距离短，
	# 否则近战会在射程外就被卸掉速度，永远追不上逃跑的敌人
	var damp_dist := minf(NO_PUSH_DIST, attack_range * 0.6)
	if dist <= 0.01 or dist >= damp_dist:
		return
	var dir := to_target / dist
	var inward := linear_velocity.dot(dir)
	if inward > 0.0:
		linear_velocity -= dir * inward


func _update_idle(delta: float) -> void:
	if _return_to_tower_if_ordered():
		return
	# 待命时不要站在水中央：自动走到最近的岸上
	if _water_escape_cd > 0.0:
		_water_escape_cd -= delta
	else:
		var pf := _get_pathfinder()
		if pf != null and pf.has_method("nearest_dry_point") \
				and pf.has_method("is_water") and bool(pf.call("is_water", global_position)):
			var dry: Vector2 = pf.call("nearest_dry_point", global_position)
			if dry.distance_to(global_position) > 8.0:
				_water_escape_cd = 2.0
				move_to(dry)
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
	if behaviors.is_empty() or _manual_control:
		return
	# 敌方矿工只会被“能打人的部队”吓跑：玩家矿工靠近不跑，继续冒险挖金
	if can_mine and team == 1 and _flee_from_nearest_threat(MINE_THREAT_RADIUS):
		return
	var enemy_count := _count_enemies_in_vision()
	var hp_ratio: float = hp / max_hp if max_hp > 0.0 else 1.0
	for row in behaviors:
		if row == null or not row.enabled:
			continue
		# 玩家单位永不自动逃跑：只有玩家手动往回拉才是撤退
		if team == 0 and row.action == UnitBehavior.Action.FLEE:
			continue
		if enemy_count < row.enemies_at_least:
			continue
		if hp_ratio > row.hp_below:
			continue
		# 已经交战时，优先级高于攻击的行（逃跑/前往/待命）仍可打断；
		# 走到攻击行说明应该继续当前的追击/攻击，不再重复下发命令
		if _state == "attack" and row.action == UnitBehavior.Action.ATTACK:
			return
		if _state == "mine" and row.action == UnitBehavior.Action.MINE:
			return
		if _execute_behavior(row):
			return


## 执行一条命中的行为；返回 false 表示条件虽满足但当前做不了，继续看下一行
func _execute_behavior(row: UnitBehavior) -> bool:
	match row.action:
		UnitBehavior.Action.ATTACK:
			if not can_attack():
				return false
			var attack_enemy := _find_attack_target(vision_range)
			if attack_enemy == null:
				return false
			return attack(attack_enemy)
		UnitBehavior.Action.FLEE:
			# 敌方矿工没真的挨打就继续冒险挖金，玩家部队只是路过不会吓跑它
			if can_mine and _recent_damage_timer <= 0.0:
				return false
			# 只有残血敌人贴脸时才回头收割；远处的残血目标不管，免得被引诱进包围圈
			var finish := _find_finishable_enemy(
				minf(FINISH_RANGE, maxf(attack_range * 1.2, 120.0)))
			if finish != null and attack(finish):
				return true
			# 只躲能还手的敌人；对面全是矿工这种不能反击的单位就继续按攻击行处理
			var flee_enemy := _find_nearest_attacker(vision_range)
			if flee_enemy == null:
				return false
			# 对面也残血、或自己已经贴脸时，回头拼命比跑更有价值
			if can_attack() and (_hp_ratio_of(flee_enemy) <= FINISH_HP_RATIO + 0.15
					or global_position.distance_to(flee_enemy.global_position) <= attack_range * 0.8):
				return attack(flee_enemy)
			# 敌方 AI：评估附近兵力，有胜算就继续打；略微劣势时部分单位会留下换命
			if _should_stand_and_fight():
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
		UnitBehavior.Action.MOVE_TO:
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
		UnitBehavior.Action.MINE:
			# 玩家矿工不自动找矿，只有右键指定才去挖；敌方矿工照常自动采矿
			if not can_mine or _hold_position or team == 0:
				return false
			var found := _find_mine_with_stand()
			if found.is_empty():
				return false
			return mine_at(found["mine"])
		UnitBehavior.Action.HOLD:
			stop_orders()
			return true
	return false


## 执行 AI 移动时暂时无视敌人，抵达后由下一次待命决策接管
func _move_ignoring_enemies(dest: Vector2) -> void:
	move_to(dest)
	_suppress_auto_engage = true


## 外部（右键金矿 / AI）命令：矿工自己去挖这座矿
func mine_at(mine: Node2D, manual := false) -> bool:
	if not can_mine or mine == null or not is_instance_valid(mine):
		return false
	if manual:
		_hold_position = false
	# 刚在这个矿卡过：先换别的，10 秒后再允许尝试
	if _mine_is_ignored(mine):
		return false
	var stand := _mine_stand_point(mine)
	if not _mine_stand_valid(mine, stand):
		return false
	var pf := _get_pathfinder()
	if pf != null and pf.has_method("is_reachable") and not pf.is_reachable(global_position, stand):
		return false
	_start_mining(mine, stand)
	return true


## 这座矿刚卡过，暂时不再尝试
func _mine_is_ignored(mine: Node2D) -> bool:
	return _mine_ignore_timer > 0.0 and _ignored_mine == mine


func _ignore_mine(mine: Node2D) -> void:
	_ignored_mine = mine
	_mine_ignore_timer = MINE_IGNORE_TIME


func _mine_stand_point(mine: Node2D) -> Vector2:
	# 围绕矿堆找一圈空位：已经在挖的矿工各占一角，新来的尽量站到没人的角度
	var outward: Vector2 = mine.get_meta("outward", Vector2.DOWN)
	var base_angle := outward.angle()
	var taken: Array[Vector2] = []
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		if other.get("_mine_target") != mine:
			continue
		if not other.has_method("is_mining") or not bool(other.call("is_mining")):
			continue
		var point = other.get("_mine_work_point")
		if point is Vector2 and (point as Vector2) != Vector2.ZERO:
			taken.append(point)
	var pf := _get_pathfinder()
	var best := Vector2.ZERO
	var best_score := -INF
	for i in MINE_SLOT_COUNT:
		var angle := base_angle + TAU * float(i) / float(MINE_SLOT_COUNT)
		var candidate := mine.global_position + Vector2.from_angle(angle) * MINE_WORK_DIST
		if not _mine_stand_valid(mine, candidate):
			continue
		if pf != null and pf.has_method("is_walkable_point") \
				and not bool(pf.call("is_walkable_point", candidate)):
			continue
		var score := INF
		for used in taken:
			score = minf(score, candidate.distance_to(used))
		if score > best_score:
			best_score = score
			best = candidate
	if best != Vector2.ZERO:
		return best
	# 一圈都站不了（矿贴着墙/水）：退回外侧默认点
	var preferred := mine.global_position + outward * MINE_WORK_DIST
	if pf != null and pf.has_method("resolve_open_goal"):
		return pf.resolve_open_goal(preferred, 2)
	return preferred


## 有可站立格且够得着才算能挖；被矿群完全包围的内部矿会返回 false
func _mine_stand_valid(mine: Node2D, stand: Vector2) -> bool:
	var dist := stand.distance_to(mine.global_position)
	return dist >= 8.0 and dist <= MINE_DIST


func _sort_mine_candidates(a: Dictionary, b: Dictionary) -> bool:
	return float(a["dist"]) < float(b["dist"])


## 找最近、没人占、旁边有可站立格、且确实走得到的金矿
func _find_mine_with_stand() -> Dictionary:
	var candidates: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group("gold_mines"):
		if not (node is Node2D):
			continue
		var mine := node as Node2D
		if _mine_is_ignored(mine):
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
	_state = "mine"
	_mine_target = mine
	_mine_work_point = stand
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
	_mine_progress_timer = 0.0
	_mine_last_pos = global_position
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
	for node in get_tree().get_nodes_in_group("attackable_buildings"):
		if _is_enemy_building(node) \
				and global_position.distance_to((node as Node2D).global_position) <= vision_range:
			n += 1
	return n


## 敌方归属的塔楼；中立的塔（team = -1）不算敌人
func _is_enemy_building(node: Node) -> bool:
	if not (node is Node2D) or not node.is_in_group("attackable_buildings"):
		return false
	var t = node.get("team")
	return t != null and int(t) >= 0 and int(t) != team


## 最近的能还手的敌人；矿工这类没有攻击能力的单位不算威胁
func _find_nearest_attacker(max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == team:
			continue
		if not _can_fight_back(other):
			continue
		var dist := global_position.distance_to((other as Node2D).global_position)
		if dist <= max_dist and dist < best_dist:
			best = other as Node2D
			best_dist = dist
	return best


func _can_fight_back(unit: Node) -> bool:
	if unit.has_method("can_attack"):
		return bool(unit.call("can_attack"))
	var dmg = unit.get("attack_damage")
	return dmg != null and float(dmg) > 0.0


## 附近有能打人的敌方部队就逃；矿工之类没有威胁的单位不算
func _flee_from_nearest_threat(max_dist: float) -> bool:
	var threat := _find_nearest_attacker(max_dist)
	if threat == null:
		return false
	var away := global_position - threat.global_position
	if away.length() < 0.01:
		away = Vector2.DOWN
	var flee_dest := global_position + away.normalized() * MINE_FLEE_DISTANCE
	var pf := _get_pathfinder()
	if pf != null and pf.has_method("resolve_open_goal"):
		flee_dest = pf.resolve_open_goal(flee_dest, 3)
	_move_ignoring_enemies(flee_dest)
	return true


## 敌方残血时是否留下继续打：附近友军总战力不低于敌军就继续；
## 略微劣势时，一部分单位会牺牲自己继续换命，打不过才逃
func _should_stand_and_fight() -> bool:
	var ally_power := 0.5 + _hp_ratio_of(self)
	var enemy_power := 0.0
	var radius := 360.0
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D) or not is_instance_valid(other):
			continue
		if not _can_fight_back(other):
			continue
		var other_team = other.get("team")
		if other_team == null:
			continue
		if global_position.distance_to((other as Node2D).global_position) > radius:
			continue
		var power := 0.5 + _hp_ratio_of(other)
		if int(other_team) == team:
			ally_power += power
		else:
			enemy_power += power
	if ally_power >= enemy_power:
		return true
	if enemy_power <= ally_power * 1.6:
		return (get_instance_id() % 3) == 0
	return false


## 拆建筑时来“打扰”的最近敌方单位
func _find_disturber(max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		if not is_instance_valid(other) or not other.is_inside_tree():
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == team:
			continue
		var dist := global_position.distance_to((other as Node2D).global_position)
		if dist < best_dist:
			best = other as Node2D
			best_dist = dist
	return best


func _hp_ratio_of(unit: Node) -> float:
	if unit == null or not is_instance_valid(unit):
		return 1.0
	var h = unit.get("hp")
	var m = unit.get("max_hp")
	if h == null or m == null or float(m) <= 0.0:
		return 1.0
	return clampf(float(h) / float(m), 0.0, 1.0)


## 范围内血量最低的敌人，用于低血量时回头收割
func _find_finishable_enemy(max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_score := INF
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == team:
			continue
		if _is_ignored(other):
			continue
		var dist := global_position.distance_to((other as Node2D).global_position)
		if dist > max_dist:
			continue
		var ratio := _hp_ratio_of(other)
		if ratio > FINISH_HP_RATIO:
			continue
		var score := dist + ratio * 200.0
		if score < best_score:
			best = other as Node2D
			best_score = score
	return best


## 攻击目标兼顾距离和残血程度：近处残血优先，远处满血不追
func _find_attack_target(max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_score := INF
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) == team:
			continue
		if _is_ignored(other):
			continue
		var dist := global_position.distance_to((other as Node2D).global_position)
		if dist > max_dist:
			continue
		var score := dist + _hp_ratio_of(other) * TARGET_HP_WEIGHT
		if score < best_score:
			best = other as Node2D
			best_score = score
	# 敌方塔楼也作为候选目标，同样越近、血越少越优先
	for node in get_tree().get_nodes_in_group("attackable_buildings"):
		if not _is_enemy_building(node) or _is_ignored(node):
			continue
		var dist := global_position.distance_to((node as Node2D).global_position)
		if dist > max_dist:
			continue
		var score := dist + _hp_ratio_of(node) * TARGET_HP_WEIGHT
		if score < best_score:
			best = node as Node2D
			best_score = score
	return best


func _is_ignored(target: Node) -> bool:
	if _ignored_timer <= 0.0 or _ignored_target == null:
		return false
	if not is_instance_valid(_ignored_target) or _ignored_target != target:
		return false
	# 目标自己又靠近到眼前就不算“追不上”，照常还手，免得站着挨打。
	# 阈值别放太宽，否则刚放弃的目标还在一小段距离外就会被立刻重新捡回来追
	return global_position.distance_to((target as Node2D).global_position) \
		> maxf(attack_range * 1.2, 120.0)


## 目标是否正在朝远离自己的方向跑
func _target_is_fleeing(target: Node2D) -> bool:
	var vel = target.get("linear_velocity")
	if not (vel is Vector2):
		return false
	var away := target.global_position - global_position
	if away.length() < 1.0:
		return false
	return (vel as Vector2).dot(away.normalized()) > 40.0


## 没有在检查器里配置优先级行时，用一套默认行为：残血逃跑，否则见敌追击
func _ensure_default_behaviors() -> void:
	if not behaviors.is_empty():
		return
	var flee := UnitBehavior.new()
	flee.action = UnitBehavior.Action.FLEE
	flee.hp_below = 0.25
	flee.enemies_at_least = 1
	behaviors.append(flee)
	if can_mine:
		return
	var fight := UnitBehavior.new()
	fight.action = UnitBehavior.Action.ATTACK
	fight.enemies_at_least = 1
	behaviors.append(fight)


func _update_move(delta: float) -> void:
	# 视野内发现敌人就停下应战；能边走边打的远程单位不停，继续走并还击
	if can_attack() and (attack_while_moving or not _suppress_auto_engage):
		_auto_attack_timer -= delta
		if _auto_attack_timer <= 0.0:
			_auto_attack_timer = 0.15
			if attack_while_moving:
				_move_fire_target = _find_attack_target(attack_range)
			else:
				var enemy := _find_attack_target(vision_range)
				if enemy != null:
					attack(enemy)
					return
	if attack_while_moving:
		_update_moving_attack(delta)

	if _follow_path(delta):
		_state = "idle"
		_straight_move = false
		_suppress_auto_engage = false
		_move_fire_target = null
		_play_idle()
		return
	_track_stuck(delta)

	# 被友军、墙体或地形卡住太久就停下别再硬挤；
	# 但如果正卡在水里，先设法走上最近的岸，别停在水中央
	if linear_velocity.length() < 30.0:
		_blocked_time += delta
		if _blocked_time >= 2.5:
			var pf := _get_pathfinder()
			if pf != null and pf.has_method("nearest_dry_point") \
					and pf.has_method("is_water") and bool(pf.call("is_water", global_position)):
				var dry: Vector2 = pf.call("nearest_dry_point", global_position)
				if dry.distance_to(global_position) > 8.0:
					_blocked_time = 0.0
					move_to(dry)
					return
			stop_orders()
	else:
		_blocked_time = 0.0


## 远程单位边走边打：目标在射程内就按冷却射击，移动不中断
func _update_moving_attack(delta: float) -> void:
	if not can_attack():
		_move_fire_target = null
		return
	if _move_fire_target != null:
		if not is_instance_valid(_move_fire_target) or not _move_fire_target.is_inside_tree():
			_move_fire_target = null
		else:
			var fire_team = _move_fire_target.get("team")
			if fire_team != null and int(fire_team) == team:
				_move_fire_target = null
			elif global_position.distance_to(_move_fire_target.global_position) > attack_range:
				_move_fire_target = null
	if _move_fire_target == null:
		return
	_attack_timer -= delta
	if _attack_timer > 0.0:
		return
	_attack_timer = attack_cooldown
	_attack_anim_left = ATTACK_ANIM_TIME
	_face((_move_fire_target.global_position - global_position).x)
	_play_attack()
	if projectile_scene != null:
		_shoot_projectile(_move_fire_target)
	elif _move_fire_target.has_method("take_damage"):
		_move_fire_target.take_damage(attack_damage, self)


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
	if _press_cooldown > 0.0:
		_press_cooldown -= delta
	var target := _attack_target
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		if _return_to_tower_if_ordered():
			return
		_state = "idle"
		_attack_target = null
		_surrounding = false
		return
	# 目标被拆掉变成中立废墟、或变成了友军，就不再打
	var target_team = target.get("team")
	if target_team != null:
		var target_team_id := int(target_team)
		var still_hostile := target_team_id != team
		if target_team_id < 0 and target.has_method("can_be_attacked_by"):
			still_hostile = bool(target.call("can_be_attacked_by", team))
		if not still_hostile:
			if _return_to_tower_if_ordered():
				return
			_state = "idle"
			_attack_target = null
			_surrounding = false
			return

	# 交战中继续按优先级检查：残血逃跑、更高优先级的待命/前往可以中断战斗
	_ai_timer -= delta
	if _ai_timer <= 0.0:
		_ai_timer = 0.2
		_run_priority_ai()
		if _state != "attack":
			return
		# 正在打满血敌人时，身边出现残血目标才切换过去收割，远处的不追；
		# 玩家手动指定的目标不自动切换
		if not _manual_control and _hp_ratio_of(_attack_target) > FINISH_HP_RATIO:
			var finish := _find_finishable_enemy(maxf(FINISH_SWITCH_DIST, attack_range))
			if finish != null and finish != _attack_target and attack(finish):
				return
		# 正在拆建筑时被敌人打扰：附近出现敌兵就先回头迎战
		if _attack_target.has_method("get_surface_distance"):
			var disturber := _find_disturber(DISTURB_RADIUS)
			if disturber != null and attack(disturber):
				_manual_control = false
				return

	if _attack_anim_left > 0.0:
		_attack_anim_left -= delta
		if _attack_anim_left <= 0.0:
			_play_idle()

	var target_pos := target.global_position
	var to_target := target_pos - global_position
	# 建筑按下半身碰撞盒算距离，近战非得贴到塔边才打得到
	var target_reach := 0.0
	if target.has_method("get_hit_radius"):
		target_reach = float(target.call("get_hit_radius"))
	var dist := maxf(0.0, to_target.length() - target_reach)
	var engage_range := attack_range
	var is_building := target.has_method("get_surface_distance")
	if is_building:
		dist = float(target.call("get_surface_distance", _move_center_point()))
		if projectile_scene == null:
			engage_range = BUILDING_MELEE_CONTACT

	var chase_goal := target_pos
	var chasing := dist > engage_range
	# 追逃跑目标时略微提速，避免同速单位永远差一截、只能跟着绕
	var pursuing_flee := chasing and not is_building and _target_is_fleeing(target)
	_walk_speed = SPEED
	if pursuing_flee:
		_walk_speed = SPEED * CHASE_SPEED_FACTOR
	if _surrounding:
		var slot := _approach_point(target_pos)
		var slot_dist := global_position.distance_to(slot)
		if dist <= engage_range:
			# 已经进入攻击范围：不再绕包围位，立刻攻击
			_surround_best_dist = INF
			_surround_stall = 0.0
		elif slot_dist > SURROUND_SLOT_DIST:
			# 走向包围位却一直不靠近：踩不到就放弃绕圈，直接压上去
			if slot_dist < _surround_best_dist - SURROUND_PROGRESS_EPS:
				_surround_best_dist = slot_dist
				_surround_stall = 0.0
			else:
				_surround_stall += delta
				if _surround_stall >= SURROUND_STALL_LIMIT:
					_surrounding = false
			if _surrounding:
				chase_goal = slot
				chasing = true
		else:
			_surround_best_dist = INF
			_surround_stall = 0.0
			# 已经站在包围位附近：守住这个位置等贴塔时机，
			# 不要反过来朝塔心寻路（塔心在阻挡区里，会把单位带得绕圈）
			chase_goal = slot

	if chasing:
		# 追逃跑单位时直接直线压上去：反复对移动目标重算 A* 会追着旧路点
		# 来回拐弯，看起来像原地转圈。直线被墙挡住才回退到寻路
		if pursuing_flee:
			_direct_timer -= delta
			if _direct_timer <= 0.0:
				_direct_timer = 0.2
				_direct_chase = _straight_reach_clear(target_pos)
			if _direct_chase:
				var direct := target_pos - global_position
				if direct.length() > 0.01:
					var approach := _avoid_walls(direct.normalized())
					linear_velocity = linear_velocity.move_toward(
						approach * _walk_speed, ACCEL * delta)
					_face(direct.x)
					_play_run()
					return
		# 自动追击追不上就放弃：残血敌人逃跑时不会一路追进敌人堆里。
		# 建筑不会跑，拆塔时不要因为绕路暂时拉不近距离就半途放弃。
		if not _manual_attack and not is_building and _should_abandon_chase(dist, delta):
			_abandon_chase(target)
			return
		# 近战拆塔：靠近后不再反复走 A*，直接朝自己的包围位/塔身走，避免来回晃
		if is_building and projectile_scene == null \
				and dist <= BUILDING_APPROACH_RANGE and _press_cooldown <= 0.0:
			var slot := _approach_point(target_pos)
			var press_in := not _surrounding \
				or global_position.distance_to(slot) <= SURROUND_SLOT_DIST \
				or dist <= BUILDING_PRESS_DIST
			var dest := target_pos
			if _surround_anchor != Vector2.ZERO:
				dest = _surround_anchor
			if not press_in:
				dest = slot
			var to_dest := dest - global_position
			if to_dest.length() > 6.0:
				# 压塔时只要目标点到塔身阻挡区之间没墙就行，不要把塔自己的碰撞盒当成墙
				var stop_before := maxf(_surround_radius, target_reach) if press_in else 0.0
				if _straight_reach_clear(dest, stop_before):
					var approach := to_dest.normalized()
					approach = _avoid_walls(approach)
					approach = _avoid_dir(approach)
					linear_velocity = linear_velocity.move_toward(
						approach * _walk_speed, ACCEL * delta)
					_face(to_target.x)
					_play_run()
					# 顶墙看门狗：原地顶了 1 秒就暂时放弃直线压塔，改用 A* 绕行。
					# 前面被友军堵住时不要判定成“顶墙”，否则会反复后撤再挤上来
					if not _friend_in_way(approach) \
							and global_position.distance_to(_last_pos) < 2.0:
						_press_stall += delta
						if _press_stall >= 1.0:
							_press_stall = 0.0
							_press_cooldown = 1.5
					else:
						_press_stall = 0.0
					_last_pos = global_position
					return
			# 直线被墙/悬崖挡住：重新用 A* 绕到包围位
			chase_goal = slot if _surrounding else target_pos
			chasing = true
		_chase_timer -= delta
		if _chase_timer <= 0.0:
			_chase_timer = 0.45
			_target = chase_goal
			_repath(_target)
		_face(to_target.x)
		if not _follow_path(delta):
			_track_stuck(delta)
		return

	_chase_stall = 0.0
	_chase_best_dist = minf(_chase_best_dist, dist)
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
			target.take_damage(attack_damage, self)
	if _attack_anim_left <= 0.0:
		_play_idle()


## 自动追击判断：目标一直在跑（距离不再缩短）或者已经把单位带离交战起点太远，
## 就放弃追击。双方移动速度一样，残血目标一旦逃跑是永远追不上的。
func _should_abandon_chase(dist: float, delta: float) -> bool:
	if global_position.distance_to(_chase_origin) > CHASE_LEASH:
		return true
	if dist < _chase_best_dist - CHASE_PROGRESS_EPS:
		_chase_best_dist = dist
		_chase_stall = 0.0
	else:
		_chase_stall += delta
	return _chase_stall >= CHASE_GIVEUP_TIME


## 放弃追击：目标进入短时黑名单，并退回交战起点附近，避免站在原地被包围
func _abandon_chase(target: Node2D) -> void:
	_ignored_target = target
	_ignored_timer = CHASE_IGNORE_TIME
	# 塔楼放出来的剑士：敌人跑掉了就回塔
	if _return_to_tower_if_ordered():
		return
	var back := _chase_origin
	var pf := _get_pathfinder()
	if pf != null and pf.has_method("resolve_open_goal"):
		back = pf.resolve_open_goal(back, 2)
	move_to(back)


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
			_ignore_mine(mine)
			_clear_mining()
			_state = "idle"
			return
		_track_stuck(delta)
		# 速度可能被卡住的抖动反复顶回 30 以上，用净位移看门狗兜底
		_mine_progress_timer += delta
		if _mine_progress_timer >= MINE_PROGRESS_WINDOW:
			if global_position.distance_to(_mine_last_pos) < MINE_PROGRESS_MIN:
				_ignore_mine(mine)
				_clear_mining()
				_state = "idle"
				return
			_mine_last_pos = global_position
			_mine_progress_timer = 0.0
		if linear_velocity.length() < 30.0:
			_blocked_time += delta
			if _blocked_time >= 2.5:
				_ignore_mine(mine)
				_clear_mining()
				_state = "idle"
				return
		else:
			_blocked_time = 0.0
		return

	# 进入可挖范围后贴近自己分到的圈位，避免所有矿工挤在同一个点
	var work_point := _mine_work_point
	if work_point == Vector2.ZERO:
		var outward: Vector2 = mine.get_meta("outward", Vector2.DOWN)
		work_point = mine.global_position + outward * MINE_WORK_DIST
	var to_work := work_point - global_position
	if to_work.length() <= MINE_WORK_ARRIVE_DIST:
		_mine_approach_time = 0.0
	else:
		_mine_approach_time += delta
		if _mine_approach_time < MINE_APPROACH_TIME:
			var dir := to_work.normalized()
			var desired := dir * minf(_walk_speed, to_work.length() * 6.0)
			linear_velocity = linear_velocity.move_toward(desired, ACCEL * delta)
			_face(to_mine.x)
			_play_run()
			return

	linear_velocity = linear_velocity.move_toward(Vector2.ZERO, IDLE_BRAKE * delta)
	_face(to_mine.x)
	_play_mine()
	# 已经走到矿边开始挖了，手动前往命令完成，之后恢复默认逃跑等行为
	_manual_control = false
	_mine_timer += delta
	if _mine_timer >= mine_duration:
		_mine_timer = 0.0
		var economy := get_tree().get_first_node_in_group("economy")
		if economy != null:
			var lo := mini(mine_gold_min, mine_gold_max)
			var hi := maxi(mine_gold_min, mine_gold_max)
			var income := randi_range(lo, hi)
			if economy.has_method("add_gold_team"):
				economy.add_gold_team(team, income)
			elif economy.has_method("add_gold"):
				economy.add_gold(income)


func _shoot_projectile(target: Node2D) -> void:
	var arrow := projectile_scene.instantiate()
	get_parent().add_child(arrow)
	arrow.global_position = global_position
	arrow.launch(team, target, attack_damage, self)


# ---------- 移动与避让 ----------

## 发起寻路请求：真正的 A* 在后续物理帧里按帧预算计算，避免多选下令时一起卡住
func _repath(goal: Vector2) -> void:
	_repath_goal = goal
	_repath_pending = true


func _process_pending_path() -> void:
	if not _repath_pending:
		return
	var frame := Engine.get_physics_frames()
	if _path_frame != frame:
		_path_frame = frame
		_path_count = 0
	if _path_count >= MAX_PATHS_PER_FRAME:
		return
	_path_count += 1
	_repath_pending = false
	_compute_path(_repath_goal)


func _compute_path(goal: Vector2) -> void:
	var blockers: Array[Vector2] = []
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D):
			continue
		# 普通追击时目标不挡路；包围走位时把目标当障碍，避免从它身上直接挤过去
		if other == _attack_target and not _surrounding:
			continue
		# 同队正在移动的单位不作为静态障碍，避免多人抢楼梯时互相把路堵死
		var other_team = other.get("team")
		if other_team != null and int(other_team) == team \
				and other.has_method("is_move_ordered") and other.is_move_ordered():
			continue
		var o := other as Node2D
		if global_position.distance_to(o.global_position) <= 320.0:
			blockers.append(o.global_position)

	var pathfinder := _get_pathfinder()
	if pathfinder != null:
		_path = pathfinder.find_path(_move_center_point(), goal, blockers)
	else:
		_path = PackedVector2Array([goal])
	if _path.is_empty():
		# 完全没路可走：就地停下，别再朝障碍直冲
		_path = PackedVector2Array([_move_center_point()])
		_target = global_position
	else:
		# 目标点在障碍里时，停在最后一个安全路点
		_target = _path[_path.size() - 1]
	_path_index = 0
	_last_pos = global_position
	_stuck_time = 0.0
	_skip_reached_points()


func _move_center_point() -> Vector2:
	return global_position + _move_center


func _get_pathfinder() -> Node:
	if _pathfinder == null or not is_instance_valid(_pathfinder):
		_pathfinder = get_tree().get_first_node_in_group("pathfinder")
	return _pathfinder


func is_move_ordered() -> bool:
	return _state == "move"


func is_idle() -> bool:
	return _state == "idle"


func is_mining() -> bool:
	return _state == "mine"


## 是否正在赶往指定塔楼（AI 判断占领小队人数用）
func is_entering_tower(tower: Node2D) -> bool:
	return _state == "enter" and _enter_tower == tower


## 接近楼梯时忽略单位间碰撞并专注沿路径走，离开后恢复
func _update_stair_mode() -> void:
	var moving := _state == "move" or _state == "enter" or _state == "attack" or _state == "mine"
	var pf := _get_pathfinder()
	var near := false
	if moving and pf != null and pf.has_method("is_near_stair"):
		near = pf.is_near_stair(global_position)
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
	var here := _move_center_point()
	while _path_index < _path.size() and here.distance_to(_path[_path_index]) <= WAYPOINT_DIST:
		_path_index += 1


## 返回 true 表示已到达最终目标
func _follow_path(delta: float) -> bool:
	_skip_reached_points()
	# 旧路已经走完、新路径还没算出来时先停下，别按直线朝目标冲
	if _repath_pending and _path_index >= _path.size():
		linear_velocity = linear_velocity.move_toward(Vector2.ZERO, IDLE_BRAKE * delta)
		return false

	var goal := _target
	if _path_index < _path.size():
		goal = _path[_path_index]

	# 碰撞圆中心贴着路径走，避免脚底节点贴墙时碰撞圆插进石头/墙角
	var offset := goal - _move_center_point()
	var at_end := _path_index >= _path.size()
	if at_end and offset.length() <= ARRIVE_DIST:
		return true
	if offset.length() <= 0.1:
		return at_end

	var dir := offset.normalized()
	var raw_dir := dir
	if _straight_move and _friendly_blocking(dir):
		# 前面已经有人了就停住，让后面出来的兵自然挤在旁边
		linear_velocity = linear_velocity.move_toward(Vector2.ZERO, IDLE_BRAKE * delta)
		_play_idle()
		return false
	if not _straight_move and not _stair_mode:
		dir = _avoid_walls(dir)
		dir = _avoid_dir(dir)
		# 交战中不因友军挡路停下，否则围攻时会来回乱晃
		if _state != "attack" and _friend_in_way(dir):
			_friend_block_time += delta
			if _friend_block_time <= FRIEND_BLOCK_GIVEUP:
				# 不能把友军（尤其正在挖矿的矿工）一路推走：先刹车，并重新寻路绕开
				_friend_repath_timer -= delta
				if _friend_repath_timer <= 0.0:
					_friend_repath_timer = FRIEND_REPATH_INTERVAL
					_repath(_repath_goal if _repath_goal != Vector2.ZERO else _target)
				linear_velocity = linear_velocity.move_toward(Vector2.ZERO, ATTACK_BRAKE * delta)
				_face(offset.x)
				_play_idle()
				return false
		else:
			_friend_block_time = 0.0
	if not _straight_move:
		_assist_push(raw_dir)
	var move_speed := _walk_speed
	var pf := _get_pathfinder()
	if pf != null and pf.has_method("is_water") and pf.is_water(global_position):
		move_speed *= WATER_SPEED_FACTOR
	# 边走边打时移速降为 1/3
	if _state == "move" and _move_fire_target != null:
		move_speed *= MOVING_ATTACK_SPEED_FACTOR
	var desired := dir * move_speed
	var accel := ACCEL
	if at_end:
		# 接近终点时减速，避免刚体带着速度冲过头
		desired = dir * minf(move_speed, offset.length() * 7.0)
		accel = 4200.0
	linear_velocity = linear_velocity.move_toward(desired, accel * delta)
	_face(offset.x)
	if _state == "move" and _attack_anim_left > 0.0:
		_attack_anim_left -= delta
	else:
		_play_run()
	return false


## 出塔直线行走时，判断前方是否已有同队伍单位挡路
func _friendly_blocking(dir: Vector2) -> bool:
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


## 前进方向上是否有停下、干活或交战中的友军；移动中的友军会自己让开，不算挡路
func _friend_in_way(dir: Vector2) -> bool:
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D) or not is_instance_valid(other):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) != team:
			continue
		if other.has_method("is_move_ordered") and bool(other.call("is_move_ordered")):
			continue
		var to: Vector2 = (other as Node2D).global_position - global_position
		var dist := to.length()
		if dist <= 6.0 or dist > FRIEND_IN_WAY_DIST:
			continue
		if dir.dot(to / dist) >= FRIEND_IN_WAY_DOT:
			return true
	return false


## 前方贴墙/贴石头时往空的一侧偏一点，沿墙滑行而不是顶死在墙角。
## 墙和石头斜着摆的时候，纯靠路径跟随很容易卡住。
func _avoid_walls(dir: Vector2) -> Vector2:
	var pf := _get_pathfinder()
	if pf == null or not pf.has_method("is_walkable_point"):
		return dir
	var center := _move_center_point()
	var side := Vector2(-dir.y, dir.x)
	var push := 0.0
	for ahead in [26.0, 52.0]:
		for s in [-1.0, 1.0]:
			if not pf.is_walkable_point(center + dir * ahead + side * 20.0 * s):
				push -= s
	if absf(push) < 0.001:
		return dir
	return (dir + side * signf(push) * 0.6).normalized()


## 从当前位置到目标点的直线是否可走。stop_before 用于目标本身在建筑阻挡区里的情况，
## 离目标这么近就停止采样，避免把建筑自己的碰撞盒当成墙。
func _straight_reach_clear(dest: Vector2, stop_before := 0.0) -> bool:
	var pf := _get_pathfinder()
	if pf == null or not pf.has_method("is_walkable_point"):
		return true
	var from := _move_center_point()
	var delta := dest - from
	var dist := delta.length()
	if dist <= 0.01:
		return true
	var usable := maxf(dist - stop_before, 0.0)
	if usable <= 1.0:
		return true
	var dir := delta / dist
	var perp := Vector2(-dir.y, dir.x)
	var steps := int(ceil(usable / 24.0))
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var p := from + dir * (usable * t)
		if not pf.is_walkable_point(p):
			return false
		# 采样单位身体两侧，避免从塔和地块之间的窄缝里硬挤；
		# 接近建筑时不再横向采样，免得把建筑自身的阻挡区当成墙
		if usable * (1.0 - t) > 40.0:
			for side in [-1.0, 1.0]:
				for reach in [12.0, 22.0]:
					if not pf.is_walkable_point(p + perp * reach * side):
						return false
	return true


func _avoid_dir(dir: Vector2) -> Vector2:
	var away := Vector2.ZERO
	var ahead_weight := 0.0
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D) or not is_instance_valid(other):
			continue
		# 追击目标不参与避让，否则会绕着猎物打转而不是贴上去
		if other == _attack_target and not _surrounding:
			continue
		var delta_pos: Vector2 = (other as Node2D).global_position - global_position
		var dist := delta_pos.length()
		if dist <= 0.01 or dist >= AVOID_RADIUS:
			continue
		var strength := 1.0 - dist / AVOID_RADIUS
		away += (-delta_pos / dist) * strength
		var forward_dot := dir.dot(delta_pos / dist)
		if forward_dot > 0.45:
			ahead_weight += strength * forward_dot

	var steer := dir + away * AVOID_WEIGHT
	if ahead_weight > 0.001:
		# 侧向选择取决于整群单位的平均位置，而不是逐个单位判定，
		# 否则人群稍微错位就会左右翻转，看起来一直在摇摆
		var side := Vector2(-dir.y, dir.x)
		var lateral := side.dot(away)
		var side_sign := signf(lateral)
		if absf(lateral) < 0.05:
			side_sign = 1.0 if (int(get_instance_id()) & 1) == 0 else -1.0
		steer += side * side_sign * 0.4 * minf(ahead_weight, 1.5)
	if steer.length() < 0.01:
		return dir
	var result := steer.normalized()
	# 平滑转向，避免相邻两帧方向突变
	if _steer_dir != Vector2.ZERO and _steer_dir.dot(result) > 0.2:
		result = _steer_dir.lerp(result, 0.35).normalized()
	_steer_dir = result
	return result


## 贴身推挤：把正前方挡路的友军顺着前进方向带起来，保证所有单位都能被推动
func _assist_push(dir: Vector2) -> void:
	var my_speed := linear_velocity.length()
	if my_speed < 20.0:
		return
	var want := my_speed * PUSH_ASSIST_SPEED_RATIO
	for other in get_tree().get_nodes_in_group("units"):
		if other == self or not (other is Node2D) or not is_instance_valid(other):
			continue
		var other_team = other.get("team")
		if other_team == null or int(other_team) != team:
			continue
		var to: Vector2 = (other as Node2D).global_position - global_position
		var dist := to.length()
		if dist <= 0.01 or dist > PUSH_CONTACT_DIST:
			continue
		var push_dir := to / dist
		if dir.dot(push_dir) < 0.4:
			continue
		var other_vel = other.get("linear_velocity")
		if not (other_vel is Vector2):
			continue
		var along: float = (other_vel as Vector2).dot(push_dir)
		if along < want:
			other.set("linear_velocity",
				(other_vel as Vector2) + push_dir * (want - along))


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
