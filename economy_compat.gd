extends "res://economy.gd"
## 兼容层：保留同伴原有的单钱包 API（gold / spend / gold_changed ...），
## 同时给手绘版提供按秒持续收入与带阵营的信号。

## 带阵营的金币变化（手绘版 UI 用这个）
signal team_gold_changed(team: int, total: int)
signal team_gold_gained(team: int, amount: int)

var _frac := {}
var _income := {}


func _ready() -> void:
	super._ready()
	for t in [0, 1]:
		_frac[t] = 0.0
		_income[t] = {}


func _process(delta: float) -> void:
	for t in _income.keys():
		var rate := income_of(t)
		if rate <= 0.0:
			continue
		_frac[t] += rate * delta
		if _frac[t] >= 1.0:
			var whole := int(_frac[t])
			_frac[t] -= float(whole)
			add_gold_team(t, whole)
			team_gold_changed.emit(t, team_gold(t))
			team_gold_gained.emit(t, whole)


## 某阵营当前每秒总收入
func income_of(team: int) -> float:
	var total := 0.0
	var book: Dictionary = _income.get(team, {})
	for k in book:
		total += float(book[k])
	return total


## 登记一条持续收入，key 相同会覆盖
func set_income(team: int, key: String, per_second: float) -> void:
	if not _income.has(team):
		_income[team] = {}
	_income[team][key] = per_second
	team_gold_changed.emit(team, team_gold(team))


func clear_income(team: int, key: String) -> void:
	if _income.has(team):
		_income[team].erase(key)
	team_gold_changed.emit(team, team_gold(team))


# ---------- 覆盖：顺手补发带阵营的信号 ----------

func spend(amount: int) -> bool:
	var ok: bool = super.spend(amount)
	if ok:
		team_gold_changed.emit(0, gold)
	return ok


func spend_team(team: int, amount: int) -> bool:
	var ok: bool = super.spend_team(team, amount)
	if ok:
		team_gold_changed.emit(team, team_gold(team))
	return ok


func add_gold(amount: int) -> void:
	super.add_gold(amount)
	team_gold_changed.emit(0, gold)
	team_gold_gained.emit(0, amount)


func refund(amount: int) -> void:
	super.refund(amount)
	team_gold_changed.emit(0, gold)


## 重新开局：金币回到初始值，清空所有持续收入（塔/矿的登记）
func reset_round() -> void:
	gold = starting_gold
	ai_gold = ai_starting_gold
	for t in _income.keys():
		_income[t] = {}
		_frac[t] = 0.0
	gold_changed.emit(gold)
	ai_gold_changed.emit(ai_gold)
	team_gold_changed.emit(0, gold)
	team_gold_changed.emit(1, ai_gold)
