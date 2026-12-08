class_name HpUnitBehavior
extends Resource
## 士兵 AI 的一条优先级行为。数组里越靠前优先级越高，条件满足就执行，不再看后面的行。

enum Action {
	ATTACK,   ## 追击并攻击视野内最近的敌人
	FLEE,     ## 远离视野内最近的敌人
	MOVE_TO,  ## 无视敌人，前往指定地点
	HOLD,     ## 原地待命，不主动接敌
	MINE,     ## 寻找附近金矿并持续挖矿
}

@export var action: Action = Action.ATTACK
@export var enabled := true
## 自身血量比例低于等于该值时条件成立；1.0 表示不按血量筛选
@export_range(0.0, 1.0, 0.01) var hp_below := 1.0
## 视野内敌人数至少达到该值条件才成立
@export var enemies_at_least := 1
## MOVE_TO：固定的世界坐标目的地
@export var destination := Vector2.ZERO
## MOVE_TO：使用单位最近一次被指定的目的地，而不是固定坐标
@export var use_unit_destination := false
## FLEE：逃跑时远离敌人的距离
@export var flee_distance := 320.0
