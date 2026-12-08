extends StaticBody2D
## 金矿：矿工右键点它就会走过来开采。
##
## player_1.gd 靠 "gold_mines" 组找它，并读可选 meta "outward"
## 决定矿工站在矿群哪一侧（默认站下方）。

@export var outward := Vector2.DOWN
## 有矿工在这里工作时，每秒产出多少金币（大矿 5，小矿 3）
@export var gold_per_second := 3.0
## 受敌方塔保护：玩家矿工来挖会立刻惊动最近的敌方塔
@export var guarded := false

## 离敌方塔这么近就算"他们的矿"（自动判定，不用手动勾）
const GUARD_RADIUS := 320.0

## gold_sheet.png 是 6 种矿横向排的图集，每格 128
const VARIANTS := [
	preload("res://graphics/decorations/gold/GoldStone1.png"),
	preload("res://graphics/decorations/gold/GoldStone2.png"),
	preload("res://graphics/decorations/gold/GoldStone3.png"),
	preload("res://graphics/decorations/gold/GoldStone4.png"),
	preload("res://graphics/decorations/gold/GoldStone5.png"),
	preload("res://graphics/decorations/gold/GoldStone6.png"),
]


func _ready() -> void:
	add_to_group("gold_mines")
	set_meta("outward", outward)


## 当前占用这座矿的矿工（每座矿只允许一个）
var worker: Node2D = null


## 尝试占用；已经有别的矿工在挖就失败
func try_reserve(who: Node2D) -> bool:
	if worker != null and is_instance_valid(worker) and worker != who:
		return false
	worker = who
	# 玩家来偷挖会惊动最近的敌方塔
	if who != null and _is_guarded():
		var t = who.get("team")
		if t != null and int(t) == 0:
			var d := get_tree().get_first_node_in_group("enemy_director")
			if d != null and d.has_method("activate_nearest"):
				d.activate_nearest(global_position)
	return true


## 挖这座矿算不算"偷矿"：手动勾了 guarded，或者离敌方塔够近
func _is_guarded() -> bool:
	if guarded:
		return true
	for t in get_tree().get_nodes_in_group("enemy_tower"):
		if not (t is Node2D):
			continue
		if (t as Node2D).global_position.distance_to(global_position) <= GUARD_RADIUS:
			return true
	return false


func release_worker(who: Node2D) -> void:
	if worker == who:
		worker = null


## 由装饰瓦片集调用：按图集横坐标挑第几种矿
## 前 3 种是小矿（3/s），后 3 种是大矿（5/s）
func apply_variant(variant_x: int, _variant_y: int) -> void:
	var i := clampi(variant_x, 0, VARIANTS.size() - 1)
	gold_per_second = 5.0 if i >= 3 else 3.0
	var s := get_node_or_null("Sprite2D") as Sprite2D
	if s == null:
		return
	s.texture = VARIANTS[i]