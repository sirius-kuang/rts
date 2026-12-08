extends Node
## 胜负判定
##   胜利：场上再也没有敌方塔（全部被我方占领）
##   失败：场上再也没有我方塔（全部被敌方占领）
## 结算时弹出胜利/失败图，并暂停游戏。

const VICTORY_TEX := "res://graphics/ui/victory.png"
const DEFEAT_TEX := "res://graphics/ui/defeat.png"

## 开局先等这么久再开始判定，避免场景刚加载时分组还没就绪
@export var start_delay := 1.5
## 判定间隔
@export var check_interval := 0.5
## 结算后是否暂停游戏
@export var pause_on_finish := true

var _elapsed := 0.0
var _timer := 0.0
var _finished := false


func _ready() -> void:
	add_to_group("outcome")
	# 每次开新的一局都把金币和收入登记清空，避免跨局残留
	if Economy != null and Economy.has_method("reset_round"):
		Economy.reset_round()


func _process(delta: float) -> void:
	if _finished:
		return
	_elapsed += delta
	if _elapsed < start_delay:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = check_interval
	_check()


func _check() -> void:
	var enemies := get_tree().get_nodes_in_group("enemy_tower")
	var players := get_tree().get_nodes_in_group("player_tower")
	if enemies.is_empty() and players.is_empty():
		return
	if enemies.is_empty():
		_finish(true)
	elif players.is_empty():
		_finish(false)


func _finish(win: bool) -> void:
	_finished = true
	_build_overlay(win)
	if pause_on_finish:
		get_tree().paused = true


func _build_overlay(win: bool) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return

	var layer := CanvasLayer.new()
	layer.layer = 100
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	scene.add_child(layer)

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.62)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var tex = load(VICTORY_TEX if win else DEFEAT_TEX)
	if tex != null:
		var img := TextureRect.new()
		img.texture = tex
		img.set_anchors_preset(Control.PRESET_FULL_RECT)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(img)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.position.y = -150.0
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(box)

	var tip := Label.new()
	tip.text = "胜利：所有敌方塔已被占领" if win else "失败：我方所有塔已失守"
	tip.add_theme_font_size_override("font_size", 30)
	tip.add_theme_constant_override("outline_size", 7)
	tip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.92))
	tip.add_theme_color_override("font_color", Color(1.0, 0.93, 0.5) if win else Color(1.0, 0.55, 0.5))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tip)

	var again := Button.new()
	again.text = "再来一次"
	again.custom_minimum_size = Vector2(220, 44)
	again.pressed.connect(_on_again)
	box.add_child(again)

	var menu := Button.new()
	menu.text = "返回主菜单"
	menu.custom_minimum_size = Vector2(220, 44)
	menu.pressed.connect(_on_menu)
	box.add_child(menu)


func _on_again() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://main_menu.tscn")
