extends CharacterBody2D
## RTS 单位：左键选中，右键下发移动命令，然后自己走过去。

const SPEED := 300.0        # 最大移动速度
const ACCEL := 1600.0       # 起步加速度
const BRAKE := 2400.0       # 刹车减速度
const ARRIVE_DIST := 6.0    # 距目标小于这个值算到达

# 选中圈（在检查器里调，你的精灵是 192x192，角色本体只占中间一块）
@export var ring_enabled := true
@export var ring_radius := 34.0
@export var ring_offset := Vector2(4.5, 26.0)

var is_selected := false:
	set(value):
		is_selected = value
		queue_redraw()

var _target := Vector2.ZERO
var _has_order := false


func _ready() -> void:
	add_to_group("selectable")     # selection.gd 靠这个组认出单位
	_target = global_position


## 外部下达移动命令
func move_to(world_pos: Vector2) -> void:
	_target = world_pos
	_has_order = true


func _physics_process(delta: float) -> void:
	if _has_order:
		var offset := _target - global_position
		if offset.length() <= ARRIVE_DIST:
			_has_order = false                                   # 到达，停下
			velocity = velocity.move_toward(Vector2.ZERO, BRAKE * delta)
		else:
			var desired := offset.normalized() * SPEED
			velocity = velocity.move_toward(desired, ACCEL * delta)
			_face(offset.x)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, BRAKE * delta)

	move_and_slide()
	_animate()


func _face(dx: float) -> void:
	if absf(dx) < 0.01:
		return
	$AnimatedSprite2D.flip_h = dx < 0.0      # 原图朝右，向左走才翻转


func _animate() -> void:
	if velocity.length() > 5.0:
		$AnimatedSprite2D.play("right_move")
	else:
		$AnimatedSprite2D.play("stand")


func _draw() -> void:
	if not is_selected or not ring_enabled:
		return
	draw_arc(ring_offset, ring_radius, 0.0, TAU, 40, Color(0.35, 1.0, 0.45), 2.0)
			
			
			
			
			
			
			
