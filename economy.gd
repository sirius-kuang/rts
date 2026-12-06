extends Node
## 全局金币经济：界面显示、生产扣费、挖矿加钱都走这里。

signal gold_changed(total: int)
## 只有挖矿等实际收入发这个信号，界面用它弹 +n
signal gold_gained(amount: int)

@export var starting_gold := 150

var gold := 0


func _ready() -> void:
	add_to_group("economy")
	gold = starting_gold


func can_afford(amount: int) -> bool:
	return gold >= amount


func spend(amount: int) -> bool:
	if amount <= 0:
		return true
	if gold < amount:
		return false
	gold -= amount
	gold_changed.emit(gold)
	return true


func add_gold(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	gold_changed.emit(gold)
	gold_gained.emit(amount)


## 取消生产时退回金币，不弹 +n
func refund(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	gold_changed.emit(gold)
