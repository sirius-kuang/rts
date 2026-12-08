extends Control
## 左上角固定金币显示，采用战役模式的大图标/大字号样式；
## 数字右侧显示最近一段时间的平均收入速度。

const GOLD_ICON := preload("res://graphics/resources/Gold_Resource.png")
## 收入速度的统计窗口（秒）与刷新间隔
const RATE_WINDOW := 10.0
const RATE_REFRESH := 0.25

var _amount: Label
var _rate: Label
## [毫秒时间戳, 金额]，只保留统计窗口内的收入事件
var _gained: Array = []
var _session_start := 0
var _rate_timer := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(18.0, 14.0)

	var box := HBoxContainer.new()
	box.name = "GoldBox"
	box.position = Vector2.ZERO
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)

	var icon := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = GOLD_ICON
	atlas.region = Rect2(44, 42, 38, 38)
	icon.texture = atlas
	icon.custom_minimum_size = Vector2(48, 48)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon)

	_amount = Label.new()
	_amount.text = "× %d" % Economy.gold
	_amount.add_theme_font_size_override("font_size", 34)
	_amount.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	_amount.add_theme_color_override("font_outline_color", Color(0.06, 0.05, 0.02, 0.95))
	_amount.add_theme_constant_override("outline_size", 6)
	_amount.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_amount)

	_rate = Label.new()
	_rate.add_theme_font_size_override("font_size", 22)
	_rate.add_theme_color_override("font_color", Color(0.62, 1.0, 0.55))
	_rate.add_theme_color_override("font_outline_color", Color(0.06, 0.05, 0.02, 0.95))
	_rate.add_theme_constant_override("outline_size", 5)
	_rate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_rate)

	_session_start = Time.get_ticks_msec()
	Economy.gold_changed.connect(_on_gold_changed)
	Economy.gold_gained.connect(_on_gold_gained)
	_refresh_rate()


func _process(delta: float) -> void:
	_rate_timer -= delta
	if _rate_timer > 0.0:
		return
	_rate_timer = RATE_REFRESH
	_refresh_rate()


func _on_gold_changed(total: int) -> void:
	_amount.text = "× %d" % total
	_refresh_rate()


## 数字右边显示当前平均每秒收入；窗口内没有收入时不显示
func _refresh_rate() -> void:
	if _rate == null:
		return
	var now := Time.get_ticks_msec()
	var cutoff := now - int(RATE_WINDOW * 1000.0)
	while not _gained.is_empty() and int(_gained[0][0]) < cutoff:
		_gained.pop_front()
	if _gained.is_empty():
		_rate.text = ""
		return
	var total := 0
	for entry in _gained:
		total += int(entry[1])
	# 开局不足一个窗口时按实际经过的时间算，避免一上来数字偏小
	var elapsed := maxf(1.0, float(now - _session_start) / 1000.0)
	var rate := float(total) / minf(RATE_WINDOW, elapsed)
	if rate >= 10.0:
		_rate.text = "(+%d/s)" % int(round(rate))
	else:
		_rate.text = "(+%.1f/s)" % rate


func _on_gold_gained(amount: int) -> void:
	_gained.append([Time.get_ticks_msec(), amount])
	_refresh_rate()

	var pop := Label.new()
	pop.text = "+%d" % amount
	pop.add_theme_font_size_override("font_size", 26)
	pop.add_theme_color_override("font_color", Color(0.55, 1.0, 0.45))
	pop.add_theme_color_override("font_outline_color", Color(0.03, 0.10, 0.02, 0.95))
	pop.add_theme_constant_override("outline_size", 4)
	pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pop.z_index = 20
	add_child(pop)

	var start := _amount.position + Vector2(_amount.size.x + 14.0, 0.0)
	start.y += randf_range(-3.0, 3.0)
	pop.position = start
	pop.modulate = Color(1, 1, 1, 1)

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(pop, "position", start + Vector2(0.0, -46.0), 0.85) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(pop, "modulate:a", 0.0, 0.85)
	tween.chain().tween_callback(pop.queue_free)
