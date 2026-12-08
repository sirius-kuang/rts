extends Area2D
## 塔顶的驻军头像：一个圆形头像代表塔里的一个单位。
##
## 圆框和自适应逻辑都在这里，内部的图你自己填：
##   打开 garrison_icon.tscn → 选中 Portrait → Texture 里拖入你的图
## 什么比例的图都能用：会被自动中心裁成正方形，再缩放到圆的大小。

## 头像直径（屏幕像素。tower.gd 对 Icons 做了 1/zoom，所以这里等于实际看到的像素）
@export var portrait_size := 40.0
## 圆框粗细
@export var ring_width := 3.0
## 圆框颜色
@export var ring_color := Color(0.16, 0.13, 0.11)
## 圆框由多少段组成，越大越圆
@export var segments := 48

## 这个头像对应的单位（由 tower.gd 赋进来）
var unit: Node2D = null

@onready var _portrait: Sprite2D = $Portrait
@onready var _ring: Line2D = $Ring
@onready var _shape: CollisionShape2D = $CollisionShape2D


func _ready() -> void:
	add_to_group("garrison_icon")
	_fit_portrait()
	_build_ring()
	_fit_hit_area()


## 外部指定头像贴图（tower.gd 按兵种传入）。
## 入树前调用会在 _ready 里统一适配；入树后调用会立刻重新适配。
func set_portrait(tex: Texture2D) -> void:
	if tex == null:
		return
	var p := get_node_or_null("Portrait") as Sprite2D
	if p == null:
		return
	p.texture = tex
	if _portrait != null:
		_fit_portrait()


## 把填进来的图自动裁成正方形并缩放到圆的直径
func _fit_portrait() -> void:
	var tex := _portrait.texture
	if tex == null:
		return

	var sz := tex.get_size()
	if sz.x <= 0.0 or sz.y <= 0.0:
		return

	var side: float = minf(sz.x, sz.y)

	if not is_equal_approx(sz.x, sz.y):
		# 非正方形：开 region，居中裁一个正方形出来，避免圆被拉成椭圆
		_portrait.region_rect = Rect2(
			Vector2((sz.x - side) * 0.5, (sz.y - side) * 0.5),
			Vector2(side, side)
		)
		_portrait.region_enabled = true
	else:
		_portrait.region_enabled = false

	_portrait.scale = Vector2.ONE * (portrait_size / side)


## 用点阵画出圆环
func _build_ring() -> void:
	var r := portrait_size * 0.5
	var n: int = maxi(segments, 8)

	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(Vector2(cos(a), sin(a)) * r)
	pts.append(pts[0])                       # 首尾闭合

	_ring.points = pts
	_ring.width = ring_width
	_ring.default_color = ring_color
	_ring.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_ring.end_cap_mode = Line2D.LINE_CAP_ROUND
	_ring.joint_mode = Line2D.LINE_JOINT_ROUND


## 点击范围跟着头像大小走
func _fit_hit_area() -> void:
	var c := _shape.shape
	if c is CircleShape2D:
		var dup := (c as CircleShape2D).duplicate()
		dup.radius = portrait_size * 0.5 + ring_width
		_shape.shape = dup
