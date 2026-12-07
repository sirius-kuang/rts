extends PanelContainer
## 塔的操作面板：顶部栏可拖动、右上角关闭；显示驻军并生产单位。

signal closed

# 面板左边缘中点相对塔原点的偏移，默认放在城堡右侧、垂直居中
@export var popup_offset := Vector2(96.0, 0.0)
# 面板离屏幕边缘至少留这么多像素
@export var edge_margin := 8.0

var _tower: Node2D = null
var _dragging := false
var _drag_offset := Vector2.ZERO
var _user_moved := false
var _badges := {}
var _minus_buttons := {}

@onready var _top_bar: Control = $Margin/VBox/TopBar
@onready var _btn_close: Button = $Margin/VBox/TopBar/Close
@onready var _count: Label = $Margin/VBox/Count
@onready var _slots: Array = [
	$Margin/VBox/Slots/Slot1,
	$Margin/VBox/Slots/Slot2,
	$Margin/VBox/Slots/Slot3,
]
@onready var _btn_sword: Button = $Margin/VBox/ProduceRow/sword
@onready var _btn_archer: Button = $Margin/VBox/ProduceRow/arrow
@onready var _btn_miner: Button = $Margin/VBox/ProduceRow/miner
@onready var _progress: ProgressBar = $Margin/VBox/Progress
@onready var _btn_release: Button = $Margin/VBox/Footer/ReleaseAll


func _ready() -> void:
	add_to_group("tower_panel")
	visible = false

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.13, 0.11, 0.68)
	bg.border_width_left = 1
	bg.border_width_top = 1
	bg.border_width_right = 1
	bg.border_width_bottom = 1
	bg.border_color = Color(0.26, 0.27, 0.23, 1.0)
	bg.set_corner_radius_all(3)
	add_theme_stylebox_override("panel", bg)

	_btn_close.pressed.connect(close)
	_btn_release.pressed.connect(_on_release_all)
	_btn_sword.pressed.connect(_on_produce.bind("sword"))
	_btn_archer.pressed.connect(_on_produce.bind("archer"))
	_btn_miner.pressed.connect(_on_produce.bind("miner"))
	_top_bar.gui_input.connect(_on_top_bar_gui_input)
	_setup_queue_ui("sword", _btn_sword)
	_setup_queue_ui("archer", _btn_archer)
	_setup_queue_ui("miner", _btn_miner)
	for btn in [_btn_sword, _btn_archer, _btn_miner]:
		(btn as Button).add_theme_font_size_override("font_size", 13)
	_btn_sword.text = "%s %d" % [UnitTypes.NAMES["sword"], UnitTypes.COSTS["sword"]]
	_btn_archer.text = "%s %d" % [UnitTypes.NAMES["archer"], UnitTypes.COSTS["archer"]]
	_btn_miner.text = "%s %d" % [UnitTypes.NAMES["miner"], UnitTypes.COSTS["miner"]]
	Economy.gold_changed.connect(_on_gold_changed)


## 在兵种按钮左上角加 xN 角标，右上角加减号
func _setup_queue_ui(unit_type: String, btn: Button) -> void:
	var badge := Label.new()
	badge.name = "QueueBadge"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_font_size_override("font_size", 12)
	badge.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	badge.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	badge.add_theme_constant_override("outline_size", 4)
	badge.anchor_left = 0.0
	badge.anchor_top = 0.0
	badge.anchor_right = 0.0
	badge.anchor_bottom = 0.0
	badge.offset_left = 5.0
	badge.offset_top = 0.0
	badge.offset_right = 45.0
	badge.offset_bottom = 18.0
	btn.add_child(badge)

	var minus := Button.new()
	minus.name = "QueueMinus"
	minus.text = "−"
	minus.focus_mode = Control.FOCUS_NONE
	minus.flat = true
	minus.tooltip_text = "减少一个排队中的%s" % UnitTypes.NAMES.get(unit_type, "单位")
	minus.add_theme_font_size_override("font_size", 13)
	minus.anchor_left = 1.0
	minus.anchor_top = 0.0
	minus.anchor_right = 1.0
	minus.anchor_bottom = 0.0
	minus.offset_left = -20.0
	minus.offset_top = 1.0
	minus.offset_right = -3.0
	minus.offset_bottom = 19.0
	minus.pressed.connect(_on_queue_minus.bind(unit_type))
	btn.add_child(minus)

	_badges[unit_type] = badge
	_minus_buttons[unit_type] = minus


# ---------- 对外接口 ----------

func open(tower: Node2D) -> void:
	if _tower != null and is_instance_valid(_tower) and _tower != tower:
		_tower.set("show_attack_range", false)
		_disconnect_tower(_tower)

	_tower = tower
	tower.set("show_attack_range", true)
	_connect_tower(_tower)
	_user_moved = false
	_dragging = false
	_refresh()

	var status := _status_panel()
	if status != null:
		status.show_tower(_tower)

	_place()            # 先用当前尺寸摆一次，避免空等一帧
	visible = true
	await get_tree().process_frame
	if _tower == tower and is_instance_valid(_tower):
		_place()        # 容器排版完成后按真实尺寸修正


func close() -> void:
	visible = false
	_dragging = false
	if _tower != null and is_instance_valid(_tower):
		_tower.set("show_attack_range", false)
		_disconnect_tower(_tower)
	_tower = null
	var status := _status_panel()
	if status != null:
		status.hide_tower()
	closed.emit()


func is_open_for(tower: Node2D) -> bool:
	return visible and _tower == tower


# ---------- 内部 ----------

func _status_panel() -> Node:
	return get_tree().get_first_node_in_group("unit_status_panel")


func _connect_tower(tower: Node2D) -> void:
	if not tower.unit_stored.is_connected(_on_tower_changed):
		tower.unit_stored.connect(_on_tower_changed)
	if not tower.unit_released.is_connected(_on_tower_changed):
		tower.unit_released.connect(_on_tower_changed)
	if not tower.production_started.is_connected(_on_production_started):
		tower.production_started.connect(_on_production_started)
	if not tower.production_progress.is_connected(_on_production_progress):
		tower.production_progress.connect(_on_production_progress)
	if not tower.production_finished.is_connected(_on_production_finished):
		tower.production_finished.connect(_on_production_finished)
	if not tower.team_changed.is_connected(_on_team_changed):
		tower.team_changed.connect(_on_team_changed)


func _disconnect_tower(tower: Node2D) -> void:
	if tower.unit_stored.is_connected(_on_tower_changed):
		tower.unit_stored.disconnect(_on_tower_changed)
	if tower.unit_released.is_connected(_on_tower_changed):
		tower.unit_released.disconnect(_on_tower_changed)
	if tower.production_started.is_connected(_on_production_started):
		tower.production_started.disconnect(_on_production_started)
	if tower.production_progress.is_connected(_on_production_progress):
		tower.production_progress.disconnect(_on_production_progress)
	if tower.production_finished.is_connected(_on_production_finished):
		tower.production_finished.disconnect(_on_production_finished)
	if tower.team_changed.is_connected(_on_team_changed):
		tower.team_changed.disconnect(_on_team_changed)


func _on_tower_changed(_unit: Node2D, _count_now: int) -> void:
	_refresh()
	if visible:
		_place()


func _refresh() -> void:
	if _tower == null or not is_instance_valid(_tower):
		return

	var n: int = _tower.units.size()
	if _tower.has_method("is_neutral") and _tower.is_neutral():
		if _tower.has_method("is_broken") and not _tower.is_broken():
			_count.text = "中立塔楼  血量 %d / %d" % [
				ceili(_tower.hp), int(_tower.max_hp)]
		else:
			_count.text = "中立塔楼  占领 %d / %d" % [
				_tower.capture_progress(), _tower.capture_units]
	else:
		_count.text = "驻军 %d / %d" % [n, _tower.capacity]

	for i in _slots.size():
		var slot: Control = _slots[i]
		var occupied := i < n
		slot.visible = occupied
		if occupied:
			var lbl := slot.get_child(0) as Label
			if lbl != null:
				var unit: Node2D = _tower.units[i]
				var unit_type: String = unit.get_meta("unit_type", "")
				lbl.text = "%s %d" % [UnitTypes.NAMES.get(unit_type, "单位"), i + 1]

	# 敌方塔楼的驻军不能由玩家放出；中立塔（可能是己方占领小队）可以
	var releasable: bool = n > 0 and (int(_tower.team) == 0
		or (_tower.has_method("is_neutral") and _tower.is_neutral()))
	_btn_release.disabled = not releasable
	_btn_sword.disabled = not _tower.can_produce("sword")
	_btn_archer.disabled = not _tower.can_produce("archer")
	_btn_miner.disabled = not _tower.can_produce("miner")
	_progress.value = _tower.production_ratio() if _tower.is_producing() else 0.0

	for unit_type in ["sword", "archer", "miner"]:
		var queued: int = _tower.queue_count(unit_type)
		var badge: Label = _badges.get(unit_type)
		if badge != null:
			badge.text = "x%d" % queued if queued > 0 else ""
		var minus: Button = _minus_buttons.get(unit_type)
		if minus != null:
			minus.visible = queued > 0


func _on_gold_changed(_total: int) -> void:
	if visible and _tower != null and is_instance_valid(_tower):
		_refresh()


func _on_release_all() -> void:
	if _tower == null or not is_instance_valid(_tower):
		return
	if _tower.has_method("release_all"):
		_tower.release_all()
	_refresh()
	_place()


func _on_produce(unit_type: String) -> void:
	if _tower == null or not is_instance_valid(_tower):
		return
	_tower.start_production(unit_type)
	_refresh()


func _on_queue_minus(unit_type: String) -> void:
	if _tower == null or not is_instance_valid(_tower):
		return
	_tower.cancel_one(unit_type)
	_refresh()


func _on_production_started(_unit_type: String, _duration: float) -> void:
	_refresh()


func _on_production_progress(ratio: float) -> void:
	_progress.value = ratio


func _on_production_finished(_unit: Node2D, _unit_type: String) -> void:
	_refresh()


func _on_team_changed(_team: int) -> void:
	_refresh()


# ---------- 拖动 ----------

func _on_top_bar_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_offset = (event as InputEventMouse).global_position - global_position
			accept_event()
		elif _dragging:
			_dragging = false
			_user_moved = true
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		global_position = (event as InputEventMouse).global_position - _drag_offset
		_user_moved = true
		accept_event()


# ---------- 摆放 ----------

func _place() -> void:
	if _tower == null or not is_instance_valid(_tower) or _user_moved:
		return

	# 世界坐标 -> 画布坐标（相机位移和 zoom 都在这条变换里）
	var canvas_pos: Vector2 = get_viewport().get_canvas_transform() * _tower.global_position
	var s: Vector2 = size
	var target: Vector2 = canvas_pos + popup_offset - Vector2(0.0, s.y * 0.5)

	# 贴到屏幕边上时别跑出去
	var vp: Vector2 = get_viewport_rect().size
	target.x = clampf(target.x, edge_margin, vp.x - s.x - edge_margin)
	target.y = clampf(target.y, edge_margin, vp.y - s.y - edge_margin)

	position = target
