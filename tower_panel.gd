extends PanelContainer
## 塔的操作面板：弹出在塔的上方，显示并管理塔里的单位。

signal closed

# 面板底边中点相对塔原点的偏移。塔图大小不同就改这个值。
@export var popup_offset := Vector2(0.0, -130.0)
# 面板离屏幕边缘至少留这么多像素
@export var edge_margin := 8.0

var _tower: Node2D = null

@onready var _title: Label = $Margin/VBox/Title
@onready var _count: Label = $Margin/VBox/Count
@onready var _slots: Array = [
	$Margin/VBox/Slots/Slot1,
	$Margin/VBox/Slots/Slot2,
	$Margin/VBox/Slots/Slot3,
]
@onready var _btn_release: Button = $Margin/VBox/Footer/ReleaseAll
@onready var _btn_close: Button = $Margin/VBox/Footer/Close


func _ready() -> void:
	add_to_group("tower_panel")
	visible = false
	_btn_close.pressed.connect(close)
	_btn_release.pressed.connect(_on_release_all)


# ---------- 对外接口 ----------

func open(tower: Node2D) -> void:
	if _tower != null and is_instance_valid(_tower) and _tower != tower:
		_disconnect_tower(_tower)

	_tower = tower
	_connect_tower(_tower)
	_refresh()

	_place()            # 先用当前尺寸摆一次，避免空等一帧
	visible = true
	await get_tree().process_frame
	if _tower == tower and is_instance_valid(_tower):
		_place()        # 容器排版完成后按真实尺寸修正


func close() -> void:
	visible = false
	if _tower != null and is_instance_valid(_tower):
		_disconnect_tower(_tower)
	_tower = null
	closed.emit()


func is_open_for(tower: Node2D) -> bool:
	return visible and _tower == tower


# ---------- 内部 ----------

func _connect_tower(tower: Node2D) -> void:
	if not tower.unit_stored.is_connected(_on_tower_changed):
		tower.unit_stored.connect(_on_tower_changed)
	if not tower.unit_released.is_connected(_on_tower_changed):
		tower.unit_released.connect(_on_tower_changed)


func _disconnect_tower(tower: Node2D) -> void:
	if tower.unit_stored.is_connected(_on_tower_changed):
		tower.unit_stored.disconnect(_on_tower_changed)
	if tower.unit_released.is_connected(_on_tower_changed):
		tower.unit_released.disconnect(_on_tower_changed)


func _on_tower_changed(_unit: Node2D, _count_now: int) -> void:
	_refresh()
	if visible:
		_place()


func _refresh() -> void:
	if _tower == null or not is_instance_valid(_tower):
		return

	var n: int = _tower.units.size()
	_count.text = "驻军 %d / %d" % [n, _tower.capacity]

	for i in _slots.size():
		var slot: Control = _slots[i]
		var occupied := i < n
		slot.visible = occupied
		if occupied:
			var lbl := slot.get_child(0) as Label
			if lbl != null:
				lbl.text = "单位 %d" % (i + 1)

	_btn_release.disabled = n == 0


func _on_release_all() -> void:
	if _tower == null or not is_instance_valid(_tower):
		return
	if _tower.has_method("release_all"):
		_tower.release_all()
	_refresh()
	_place()


func _place() -> void:
	if _tower == null or not is_instance_valid(_tower):
		return

	# 世界坐标 -> 画布坐标（相机位移和 zoom 都在这条变换里）
	var canvas_pos: Vector2 = get_viewport().get_canvas_transform() * _tower.global_position
	var s: Vector2 = size
	var target: Vector2 = canvas_pos + popup_offset - Vector2(s.x * 0.5, s.y)

	# 贴到屏幕边上时别跑出去
	var vp: Vector2 = get_viewport_rect().size
	target.x = clampf(target.x, edge_margin, vp.x - s.x - edge_margin)
	target.y = clampf(target.y, edge_margin, vp.y - s.y - edge_margin)

	position = target