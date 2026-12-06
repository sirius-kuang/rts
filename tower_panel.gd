extends PanelContainer
## 塔的训练面板：点塔弹出，只负责生产，不显示驻军。
## 驻军现在显示在塔顶的图标上（见 garrison_icon.tscn / tower.gd）。

signal closed

# 面板底边中点相对塔原点的偏移（单位是屏幕像素）。
@export var popup_offset := Vector2(0.0, -130.0)
# 面板离屏幕边缘至少留这么多像素
@export var edge_margin := 8.0

var _tower: Node2D = null


func _ready() -> void:
	add_to_group("tower_panel")
	visible = false
	# 「剑士」按钮的信号不在这里连，
	# 它写在 tower_panel.tscn 末尾的 [connection] 段里，指向 _on_sword_pressed()，
	# 这样在编辑器的 Node 面板里能看到一条真实的连接。


# ---------- 对外接口 ----------

func open(tower: Node2D) -> void:
	_tower = tower
	_place()            # 先按当前尺寸摆一次，避免空等一帧
	visible = true
	await get_tree().process_frame
	if _tower == tower and is_instance_valid(_tower):
		_place()        # 容器排版完成后按真实尺寸修正


func close() -> void:
	visible = false
	_tower = null
	closed.emit()


func is_open_for(tower: Node2D) -> bool:
	return visible and _tower == tower


# ---------- 按钮回调 ----------

## 「剑士」按钮：让当前这座塔生产一个 player1
func _on_sword_pressed() -> void:
	if _tower == null or not is_instance_valid(_tower):
		return
	if _tower.has_method("produce"):
		_tower.call("produce")


# ---------- 定位 ----------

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
