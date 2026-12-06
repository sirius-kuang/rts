extends StaticBody2D
## 塔：检测并容纳范围内的单位；在塔顶显示驻军图标；可以生产新单位。

signal unit_stored(unit: Node2D, count: int)
signal unit_released(unit: Node2D, count: int)

const UNIT_SCENE = preload("res://player1.tscn")
const ICON_SCENE = preload("res://garrison_icon.tscn")

## 图标之间的间距。Icons 节点做了 1/zoom 缩放，所以这里的单位等于屏幕像素。
const ICON_GAP := 46.0

@export var capacity := 3
@export var detect_radius := 130.0
## 生产出来的单位落在塔的这个偏移处。
## 必须比 detect_radius 远，否则单位一生成就会被塔自己的检测圈收进去。
@export var spawn_offset := Vector2(0, 200)

var units: Array[Node2D] = []

var _area: Area2D
@onready var _icons: Node2D = $Icons


func _ready() -> void:
	add_to_group("garrisonable")

	# 图标是屏幕级的 UI：用 1/zoom 抵消相机缩放，图标才会保持恒定大小，
	# 否则在 0.33 倍缩放下半屏只有几个像素，根本点不中。
	var cam := get_viewport().get_camera_2d()
	if cam != null and cam.zoom.x > 0.0:
		_icons.scale = Vector2.ONE / cam.zoom.x

	# 检测圈：只认 player 层，用来自动收容走进范围的单位
	_area = Area2D.new()
	_area.collision_layer = 0
	_area.collision_mask = 4
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = detect_radius
	cs.shape = circle
	_area.add_child(cs)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)

	_rebuild_icons()


func is_full() -> bool:
	return units.size() >= capacity


func count() -> int:
	return units.size()


# ---------- 生产 ----------

## 生产一个单位，落在塔下方，生成后立刻可以点选和指挥
func produce() -> Node2D:
	var unit := UNIT_SCENE.instantiate() as CharacterBody2D
	if unit == null:
		return null

	# 必须在入树之前设好碰撞层。
	# player1.tscn 根节点本身没写碰撞层，层是在 map.tscn 的实例上覆盖的，
	# 新实例不会继承那个覆盖，所以要在这里补上，否则单位是 layer 1、点不中。
	unit.collision_layer = 4          # player 层
	unit.collision_mask = 3           # terrain + water

	var parent := get_parent()
	if parent == null:
		parent = get_tree().current_scene
	parent.add_child(unit)
	unit.global_position = global_position + spawn_offset

	return unit


# ---------- 收容 / 放出 ----------

## 容纳：隐藏 + 停止物理 + 移出可选组 + 在塔顶加一个图标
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
	_rebuild_icons()
	return true


## 放出指定单位，落在塔底
func release(unit: Node2D) -> bool:
	var idx := units.find(unit)
	if idx < 0:
		return false
	units.remove_at(idx)
	_put_back_on_ground(unit)
	unit_released.emit(unit, units.size())
	_rebuild_icons()
	return true


## 全部放出来，落在塔底
func release_all() -> void:
	if units.is_empty():
		return
	for i in range(units.size() - 1, -1, -1):
		var u := units[i]
		units.remove_at(i)
		if not is_instance_valid(u):
			continue
		_put_back_on_ground(u)
		unit_released.emit(u, units.size())
	_rebuild_icons()


## 把单位从"被收容"状态恢复成场上的普通单位
func _put_back_on_ground(u: Node2D) -> void:
	if not is_instance_valid(u):
		return
	u.global_position = global_position + Vector2(randf_range(-20.0, 20.0), 120.0)
	u.velocity = Vector2.ZERO
	u.visible = true
	u.set_physics_process(true)
	u.add_to_group("selectable")


# ---------- 塔顶图标 ----------

func _rebuild_icons() -> void:
	if _icons == null:
		return

	for c in _icons.get_children():
		_icons.remove_child(c)
		c.queue_free()

	var n := units.size()
	for i in n:
		var icon = ICON_SCENE.instantiate()
		_icons.add_child(icon)
		icon.unit = units[i]
		icon.position = Vector2((i - (n - 1) * 0.5) * ICON_GAP, 0.0)


# ---------- 检测 ----------

func _on_body_entered(body: Node2D) -> void:
	if is_full() or not body.is_in_group("selectable"):
		return
	store(body)
