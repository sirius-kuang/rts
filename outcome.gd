extends Node
## 胜负判定与结算：复用战役模式的胜利/失败图与结算面板。
##   战役模式：场上的 player_tower / enemy_tower 分组见底即分胜负；
##   自由模式：按阵营统计所有可驻守据点（双方老家 + 被占领的塔），
##             敌方据点全丢=胜利，我方据点全丢=失败。
## 结算时弹出胜利/失败图，并暂停游戏。

const VICTORY_TEX := "res://graphics/ui/victory.png"
const DEFEAT_TEX := "res://graphics/ui/defeat.png"

## 开局先等这么久再开始判定，避免场景刚加载时城堡/塔还没生成
@export var start_delay := 3.0
## 判定间隔
@export var check_interval := 0.5
## 结算后是否暂停游戏
@export var pause_on_finish := true
@export var victory_text := "胜利：敌方所有据点已被占领"
@export var defeat_text := "失败：我方所有据点已失守"
## 自由模式开局玩家额外金币：150 + 350 = 500 起手，AI 保持 150
const PLAYER_START_BONUS := 350

var _elapsed := 0.0
var _timer := 0.0
var _finished := false
## 至少见过双方各有一个据点之后再开始判定，避免生成过程中误判
var _armed := false


func _ready() -> void:
	add_to_group("outcome")
	if Economy != null and Economy.has_method("reset_round"):
		Economy.reset_round()
		Economy.gold += PLAYER_START_BONUS
		Economy.gold_changed.emit(Economy.gold)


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
	var result := _evaluate()
	if result > 0:
		_finish(true)
	elif result < 0:
		_finish(false)


## 1 = 胜利，-1 = 失败，0 = 继续
func _evaluate() -> int:
	# 战役模式：显式的玩家/敌方塔分组
	var enemies := get_tree().get_nodes_in_group("enemy_tower")
	var players := get_tree().get_nodes_in_group("player_tower")
	if not enemies.is_empty() or not players.is_empty():
		if enemies.is_empty() and not players.is_empty():
			return 1
		if players.is_empty() and not enemies.is_empty():
			return -1
		return 0

	var player_buildings := _count_team_buildings(0)
	var enemy_buildings := _count_team_buildings(1)
	if player_buildings > 0 and enemy_buildings > 0:
		_armed = true
		return 0
	if not _armed:
		return 0
	if enemy_buildings == 0 and player_buildings > 0:
		return 1
	if player_buildings == 0 and enemy_buildings > 0:
		return -1
	return 0


func _count_team_buildings(team_id: int) -> int:
	var n := 0
	for node in get_tree().get_nodes_in_group("garrisonable"):
		if not is_instance_valid(node):
			continue
		var t = node.get("team")
		if t != null and int(t) == team_id:
			n += 1
	return n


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
	tip.text = victory_text if win else defeat_text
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
