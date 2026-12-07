extends Node2D
## 主菜单：战役模式加载固定地图注册表里的场景，自由模式进入随机地图。

const Campaign = preload("res://campaign_config.gd")
const GAME_SCENE := "res://map.tscn"

@onready var _campaign_button: Button = $UI/Root/Center/Panel/VBox/Campaign
@onready var _free_button: Button = $UI/Root/Center/Panel/VBox/Free
@onready var _status: Label = $UI/Root/Center/Panel/VBox/Status


func _ready() -> void:
	_campaign_button.pressed.connect(_on_campaign_pressed)
	_free_button.pressed.connect(_on_free_pressed)
	_status.visible = false


func _on_free_pressed() -> void:
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_campaign_pressed() -> void:
	var stage := Campaign.get_first_stage()
	if stage.is_empty():
		_show_status("战役地图尚未配置：在 campaign_config.gd 的 STAGES 里登记固定地图场景")
		return
	var path := String(stage.get("scene", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		_show_status("战役地图路径无效：" + path)
		return
	get_tree().change_scene_to_file(path)


func _show_status(text: String) -> void:
	_status.text = text
	_status.visible = true
