extends Node2D
## 可复用的血条组件。
##
## 挂在任何单位节点下面，位置摆到"头顶"即可。
## 它只负责显示，不含任何战斗逻辑 —— 等你有血量了这样调用：
##
##     $HealthBar.set_health(当前血量, 最大血量)
##
## 也可以直接改 value / max_value 两个属性。

signal changed(value: float, max_value: float)

## 血条宽度（屏幕像素。脚本会自动抵消相机缩放 + 头顶位置偏移）
@export var bar_width := 36.0
## 血条高度（屏幕像素）
@export var bar_height := 5.0

@export_group("颜色")
@export var border_color := Color(0.10, 0.09, 0.08, 1.0)
@export var empty_color := Color(0.24, 0.11, 0.11, 1.0)
## 固定填充色：己方绿色、敌方红色；不随血量变化
@export var fill_color := Color(0.42, 0.85, 0.42, 1.0):
	set(v):
		fill_color = v
		queue_redraw()

@export_group("行为")
## 满血时隐藏（RTS 常见做法：没掉血就不显示）
@export var hide_when_full := false
## 嵌套在另一个已经抵消相机缩放的血条下面时关掉，避免双重缩放
@export var counter_scale := true

@export var max_value := 100.0:
	set(v):
		max_value = maxf(v, 0.001)
		value = clampf(value, 0.0, max_value)
		queue_redraw()

@export var value := 100.0:
	set(v):
		value = clampf(v, 0.0, max_value)
		_refresh()


func _ready() -> void:
	_sync_zoom_scale()
	_refresh()


func _process(_delta: float) -> void:
	# 相机 zoom 会被 tween 动画改变，所以每帧校正一次：
	# 保证所有血条在任何缩放、任何生成时刻下都是同一个屏幕尺寸。
	_sync_zoom_scale()


# ---------- 对外接口 ----------

## 一行设置当前血量和上限
func set_health(current: float, maximum: float) -> void:
	max_value = maximum
	value = current


## 按 0~1 的比例设置
func set_ratio(r: float) -> void:
	value = max_value * clampf(r, 0.0, 1.0)


## 按阵营设置固定颜色：0 己方绿，1 敌方红，其余中立灰
func set_team_color(team_id: int) -> void:
	if team_id == 0:
		fill_color = Color(0.42, 0.85, 0.42, 1.0)
	elif team_id == 1:
		fill_color = Color(0.90, 0.30, 0.30, 1.0)
	else:
		fill_color = Color(0.72, 0.72, 0.72, 1.0)


## 当前比例 0~1
func ratio() -> float:
	return clampf(value / max_value, 0.0, 1.0)


# ---------- 内部 ----------

## 抵消相机缩放，让血条在任何缩放下都是同样的屏幕大小
func _sync_zoom_scale() -> void:
	if not counter_scale:
		if not scale.is_equal_approx(Vector2.ONE):
			scale = Vector2.ONE
		return
	var cam := get_viewport().get_camera_2d()
	if cam == null or cam.zoom.x <= 0.0:
		return
	var want: float = 1.0 / cam.zoom.x
	if not is_equal_approx(scale.x, want):
		scale = Vector2(want, want)


func _refresh() -> void:
	visible = not (hide_when_full and is_equal_approx(value, max_value))
	changed.emit(value, max_value)
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(bar_width, 1.0)
	var h: float = maxf(bar_height, 1.0)
	var left: float = -w * 0.5

	# 外描边
	draw_rect(Rect2(left - 1.0, -1.0, w + 2.0, h + 2.0), border_color, true)
	# 空槽
	draw_rect(Rect2(left, 0.0, w, h), empty_color, true)

	var r: float = ratio()
	if r <= 0.0:
		return
	# 颜色只按阵营区分，不随血量变化
	draw_rect(Rect2(left, 0.0, w * r, h), fill_color, true)
