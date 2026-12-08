## 兵种配置的唯一来源：显示名、场景、生产时间。

const ORDER := ["sword", "archer", "miner"]
const NAMES := {
	"sword": "剑士",
	"archer": "弓箭手",
	"miner": "矿工",
}
const SCENES := {
	"sword": preload("res://handpainted/warrior.tscn"),
	"archer": preload("res://handpainted/player1.tscn"),
	"miner": preload("res://handpainted/miner.tscn"),
}
const PRODUCE_TIMES := {
	"sword": 2.5,
	"archer": 3.5,
	"miner": 2.0,
}
const COSTS := {
	"sword": 75,
	"archer": 125,
	"miner": 50,
}
