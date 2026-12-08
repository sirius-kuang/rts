extends Node
## 多阵营金币：每个阵营一个账户，支持"按秒持续收入"（塔、矿脉）和一次性收支（造价、挖矿）。

## 金币总数变化（每秒收入也会触发），界面用它刷新数字和 (+N/s)
signal gold_changed(team: int, total: int)
## 只有一次性收入（挖矿等）发这个，界面用它弹 +n
signal gold_gained(team: int, amount: int)

@export var starting_gold := 50

var _gold := {}
var _frac := {}
var _income := {}


func _ready() -> void:
	add_to_group("economy")
	for team in [0, 1]:
		_gold[team] = starting_gold
		_frac[team] = 0.0
		_income[team] = {}


func _process(delta: float) -> void:
	for team in _income.keys():
		var rate := income_of(team)
		if rate <= 0.0:
			continue
		_frac[team] += rate * delta
		if _frac[team] >= 1.0:
			var whole := int(_frac[team])
			_frac[team] -= float(whole)
			_grant(team, whole, false)


# ---------- 查询 ----------

func gold_of(team: int) -> int:
	return int(_gold.get(team, 0))


## 当前每秒总收入
func income_of(team: int) -> float:
	var total := 0.0
	var book: Dictionary = _income.get(team, {})
	for key in book:
		total += float(book[key])
	return total


func can_afford(team: int, amount: int) -> bool:
	return gold_of(team) >= amount


# ---------- 支出 ----------

func spend(team: int, amount: int) -> bool:
	if amount <= 0:
		return true
	if gold_of(team) < amount:
		return false
	_gold[team] = gold_of(team) - amount
	gold_changed.emit(team, gold_of(team))
	return true


## 取消生产时退回金币，不弹 +n
func refund(team: int, amount: int) -> void:
	if amount <= 0:
		return
	_gold[team] = gold_of(team) + amount
	gold_changed.emit(team, gold_of(team))


# ---------- 一次性收入 ----------

## pop = true 时界面会弹 +n
func add_gold(team: int, amount: int, pop := true) -> void:
	if amount <= 0:
		return
	_grant(team, amount, pop)


func _grant(team: int, amount: int, pop: bool) -> void:
	_gold[team] = gold_of(team) + amount
	gold_changed.emit(team, gold_of(team))
	if pop:
		gold_gained.emit(team, amount)


# ---------- 持续收入 ----------

## 登记一条每秒收入，key 相同会覆盖。塔、矿脉都用这个。
func set_income(team: int, key: String, per_second: float) -> void:
	if not _income.has(team):
		_income[team] = {}
	_income[team][key] = per_second
	gold_changed.emit(team, gold_of(team))


func clear_income(team: int, key: String) -> void:
	if _income.has(team):
		_income[team].erase(key)
	gold_changed.emit(team, gold_of(team))
