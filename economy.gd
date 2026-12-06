extends Node
## 全局金币经济：界面显示、生产扣费、挖矿加钱都走这里。

signal gold_changed(total: int)
## 只有挖矿等实际收入发这个信号，界面用它弹 +n
signal gold_gained(amount: int)
## AI 钱包变化（1v1 里除玩家外的阵营共用）
signal ai_gold_changed(total: int)

@export var starting_gold := 150
@export var ai_starting_gold := 150

var gold := 0
var ai_gold := 0


func _ready() -> void:
	add_to_group("economy")
	gold = starting_gold
	ai_gold = ai_starting_gold


func team_gold(team: int) -> int:
	return gold if team == 0 else ai_gold


func can_afford_team(team: int, amount: int) -> bool:
	return team_gold(team) >= amount


## 按阵营扣钱：0 = 玩家，其它 = AI
func spend_team(team: int, amount: int) -> bool:
	if amount <= 0:
		return true
	if team == 0:
		return spend(amount)
	if ai_gold < amount:
		return false
	ai_gold -= amount
	ai_gold_changed.emit(ai_gold)
	return true


## 按阵营收钱：挖矿用这个，AI 矿工的收入进 AI 钱包
func add_gold_team(team: int, amount: int) -> void:
	if amount <= 0:
		return
	if team == 0:
		add_gold(amount)
		return
	ai_gold += amount
	ai_gold_changed.emit(ai_gold)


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


## 按阵营退款；AI 塔楼被拆时把未完成的生产费退回去
func refund_team(team_id: int, amount: int) -> void:
	if amount <= 0:
		return
	if team_id == 0:
		refund(amount)
		return
	ai_gold += amount
	ai_gold_changed.emit(ai_gold)
