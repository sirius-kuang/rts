extends Control
## 左上角固定金币显示；每次获得金币时在数量右侧弹出一个上浮的 +n。

const GOLD_ICON := preload("res://graphics/resources/Gold_Resource.png")

var _amount: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(14.0, 10.0)

	var box := HBoxContainer.new()
	box.name = "GoldBox"
	box.position = Vector2.ZERO
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)

	var icon := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = GOLD_ICON
	atlas.region = Rect2(44, 42, 38, 38)
	icon.texture = atlas
	icon.custom_minimum_size = Vector2(30, 30)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon)

	_amount = Label.new()
	_amount.text = "× %d" % Economy.gold
	_amount.add_theme_font_size_override("font_size", 20)
	_amount.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	_amount.add_theme_color_override("font_outline_color", Color(0.06, 0.05, 0.02, 0.95))
	_amount.add_theme_constant_override("outline_size", 4)
	_amount.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_amount)

	Economy.gold_changed.connect(_on_gold_changed)
	Economy.gold_gained.connect(_on_gold_gained)


func _on_gold_changed(total: int) -> void:
	_amount.text = "× %d" % total


func _on_gold_gained(amount: int) -> void:
	var pop := Label.new()
	pop.text = "+%d" % amount
	pop.add_theme_font_size_override("font_size", 17)
	pop.add_theme_color_override("font_color", Color(0.55, 1.0, 0.45))
	pop.add_theme_color_override("font_outline_color", Color(0.03, 0.10, 0.02, 0.95))
	pop.add_theme_constant_override("outline_size", 4)
	pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pop.z_index = 20
	add_child(pop)

	var start := _amount.position + Vector2(_amount.size.x + 8.0, 0.0)
	start.y += randf_range(-3.0, 3.0)
	pop.position = start
	pop.modulate = Color(1, 1, 1, 1)

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(pop, "position", start + Vector2(0.0, -30.0), 0.85) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(pop, "modulate:a", 0.0, 0.85)
	tween.chain().tween_callback(pop.queue_free)
