extends PanelContainer
## 右侧状态栏：显示当前选中单位 / 塔楼驻军的兵种数量。
## 点击兵种框：选中同类型单位，或只放出塔里该类型单位。

signal unit_type_clicked(unit_type: String)

@onready var _title: Label = $Margin/VBox/Title
@onready var _grid: GridContainer = $Margin/VBox/Types

var _mode := "selection"     # selection / tower
var _last_selection: Array[Node2D] = []
var _tower: Node2D = null
var _refresh_pending := false


func _ready() -> void:
	add_to_group("unit_status_panel")
	visible = false

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.13, 0.11, 0.55)
	bg.border_width_left = 1
	bg.border_color = Color(0.26, 0.27, 0.23, 1.0)
	add_theme_stylebox_override("panel", bg)

	_title.add_theme_color_override("font_color", Color(0.85, 0.87, 0.80))


# 选中状态框按 Esc 收起（塔楼驻军状态不受影响）
func _unhandled_input(event: InputEvent) -> void:
	if _mode == "selection" and visible and event.is_action_pressed("ui_cancel"):
		visible = false
		get_viewport().set_input_as_handled()


# ---------- 对外接口 ----------

func show_selection(units: Array[Node2D]) -> void:
	_last_selection = units.duplicate()
	if _mode == "tower":
		return
	_refresh()


func show_tower(tower: Node2D) -> void:
	_disconnect_tower()
	_tower = tower
	_mode = "tower"
	if _tower != null and is_instance_valid(_tower):
		if not _tower.unit_stored.is_connected(_on_tower_changed):
			_tower.unit_stored.connect(_on_tower_changed)
		if not _tower.unit_released.is_connected(_on_tower_changed):
			_tower.unit_released.connect(_on_tower_changed)
		if not _tower.team_changed.is_connected(_on_tower_team_changed):
			_tower.team_changed.connect(_on_tower_team_changed)
	_refresh()


func hide_tower() -> void:
	_disconnect_tower()
	_tower = null
	_mode = "selection"
	_refresh()


# ---------- 内部 ----------

func _display_units() -> Array:
	if _mode == "tower":
		if _tower == null or not is_instance_valid(_tower):
			return []
		return _tower.units
	return _last_selection


func _refresh() -> void:
	_refresh_pending = false
	_clear_buttons()

	var units := _display_units()
	var counts := {}
	var total := 0
	for u in units:
		if u == null or not is_instance_valid(u):
			continue
		var t := _unit_type(u)
		counts[t] = int(counts.get(t, 0)) + 1
		total += 1

	if counts.is_empty():
		visible = false
		return

	if _mode == "selection" and total < 2:
		visible = false
		return

	if _mode == "tower" and _tower != null and is_instance_valid(_tower):
		var tower_name := "塔楼"
		if _tower.has_method("is_neutral") and _tower.is_neutral():
			tower_name = "中立塔楼"
		_title.text = "%s驻军 %d / %d" % [tower_name, total, int(_tower.capacity)]
	else:
		_title.text = "已选单位 %d" % total

	for t in _sorted_types(counts):
		_grid.add_child(_make_type_button(t, int(counts[t])))

	visible = true


func _sorted_types(counts: Dictionary) -> Array:
	var out := []
	for t in UnitTypes.ORDER:
		if counts.has(t):
			out.append(t)
	for t in counts:
		if not out.has(t):
			out.append(t)
	return out


func _unit_type(unit: Node2D) -> String:
	var t = unit.get("unit_type")
	return "" if t == null else String(t)


func _type_name(unit_type: String) -> String:
	return UnitTypes.NAMES.get(unit_type, unit_type)


func _clear_buttons() -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()


func _make_type_button(unit_type: String, amount: int) -> Button:
	var b := Button.new()
	b.text = "%s × %d" % [_type_name(unit_type), amount]
	b.custom_minimum_size = Vector2(0, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE

	b.add_theme_stylebox_override("normal", _button_style(Color(0.23, 0.25, 0.22, 1.0), Color(0.34, 0.36, 0.31)))
	b.add_theme_stylebox_override("hover", _button_style(Color(0.30, 0.32, 0.28, 1.0), Color(0.42, 0.44, 0.38)))
	b.add_theme_stylebox_override("pressed", _button_style(Color(0.17, 0.18, 0.16, 1.0), Color(0.30, 0.32, 0.28)))
	b.add_theme_color_override("font_color", Color(0.82, 0.84, 0.78))
	b.add_theme_color_override("font_hover_color", Color(0.92, 0.94, 0.86))
	b.add_theme_color_override("font_pressed_color", Color(0.68, 0.70, 0.64))
	b.add_theme_font_size_override("font_size", 15)

	b.pressed.connect(_on_type_pressed.bind(unit_type))
	return b


func _button_style(color: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_width_left = 1
	s.border_width_top = 1
	s.border_width_right = 1
	s.border_width_bottom = 1
	s.border_color = border
	s.set_corner_radius_all(2)
	s.content_margin_left = 10.0
	s.content_margin_right = 10.0
	s.content_margin_top = 6.0
	s.content_margin_bottom = 6.0
	return s


func _on_type_pressed(unit_type: String) -> void:
	if _mode == "tower":
		if _tower != null and is_instance_valid(_tower):
			var allowed: bool = int(_tower.team) == 0 \
				or (_tower.has_method("is_neutral") and _tower.is_neutral())
			if allowed:
				_tower.release_type(unit_type)
		_queue_refresh()
	else:
		# 延后一帧，避免在按钮自己的 pressed 信号里把它删掉
		call_deferred("_emit_type_clicked", unit_type)


func _emit_type_clicked(unit_type: String) -> void:
	unit_type_clicked.emit(unit_type)


func _on_tower_changed(_unit: Node2D, _count_now: int) -> void:
	_queue_refresh()


func _on_tower_team_changed(_team: int) -> void:
	_queue_refresh()


func _queue_refresh() -> void:
	if _refresh_pending:
		return
	_refresh_pending = true
	call_deferred("_refresh")


func _disconnect_tower() -> void:
	if _tower == null or not is_instance_valid(_tower):
		_tower = null
		return
	if _tower.unit_stored.is_connected(_on_tower_changed):
		_tower.unit_stored.disconnect(_on_tower_changed)
	if _tower.unit_released.is_connected(_on_tower_changed):
		_tower.unit_released.disconnect(_on_tower_changed)
