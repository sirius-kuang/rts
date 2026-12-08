class_name CampaignConfig
extends RefCounted
## 战役模式固定地图注册表。
##
## 做固定地图的人只需要：
##   1. 准备一个固定地图场景（可复制 map.tscn，把 MapGenerator 的
##      generate_on_start 关掉，并用 tools/bake_map.tscn 烘焙好导航数据；
##      也可以直接手摆地形）；
##   2. 把 {"name": "关卡名", "scene": "res://campaign/xxx.tscn"} 加进 STAGES。
## 主菜单的“战役模式”按钮会加载 STAGES 里的第一关。

const STAGES := [
	{"name": "手绘地图", "scene": "res://handpainted/map.tscn"},
]


static func get_first_stage() -> Dictionary:
	for stage in STAGES:
		return stage
	return {}


static func is_configured() -> bool:
	return not STAGES.is_empty()
