"""

这是一个可以直接运行的 1v1 模拟：AI 老家是一座可占领塔楼，AI 会

- 先造矿工挖矿（优先自家半场的矿），按自家矿数和兵力动态扩矿，最多 9 个；
- 用和玩家相同的价格、生产时间出兵，近战 : 远程保持约 2:1，并针对玩家阵容反制；
- 兵力不够时守家、派小股部队切玩家矿工、被偷矿时叫队友帮忙；
- 兵力攒到 6 个后开始推进，把部队拆成攻城组、袭扰组、前哨组；
- 派 3 个兵占领中立塔楼，之后塔楼会持续产金；
- 同一个目标最多 3 个兵、同一建筑最多 4 个兵，避免全军挤在一起。

单位的移动直接使用 astar_pathfinding.py 里的 A*，地图使用 map_generation.py
生成。三个文件串起来就是一套完整的“地图 → 寻路 → AI”最小演示。

运行：
    python ai_design.py --seed 1
    python ai_design.py --seed 42 --seconds 200 --width 80 --height 80
"""

from __future__ import annotations

import argparse
import math
import random
from dataclasses import dataclass, field

from astar_pathfinding import GridPathfinder
from map_generation import GeneratedMap, Point, generate_map

# 原版参数是按像素写的，一格 = 64 像素，这里统一换算成格
TILE_SIZE = 64.0


def px(value: float) -> float:
    return value / TILE_SIZE


# 兵种价格和生产时间（与 unit_types.gd 一致）
UNIT_NAMES = {"sword": "剑士", "archer": "弓箭手", "miner": "矿工"}
COSTS = {"sword": 75, "archer": 100, "miner": 50}
PRODUCE_TIMES = {"sword": 2.5, "archer": 3.5, "miner": 2.0}
# 双方兵种属性完全相同，只靠颜色区分
UNIT_STATS = {
    "miner": dict(hp=90.0, speed=2.8, damage=0.0, attack_range=0.0,
                  can_mine=True, can_attack=False),
    "sword": dict(hp=220.0, speed=2.6, damage=26.0, attack_range=1.2,
                  can_mine=False, can_attack=True),
    "archer": dict(hp=140.0, speed=2.3, damage=20.0, attack_range=5.0,
                   can_mine=False, can_attack=True),
}

MINER_INCOME = 5.0          # 每个正在挖矿的矿工每秒给阵营带来的金币
TOWER_INCOME = 2.0          # AI 占领的塔楼每秒产金
STARTING_GOLD = 150         # 和 economy.gd 的 starting_gold 一致
CAPTURE_UNITS = 3           # 3 个兵占领塔楼
HOME_MAX_HP = 2000.0
TARGET_RADIUS = 0.5
HOME_RADIUS = 1.5

# ---------- AI 参数（原版 export 变量） ----------
MINER_TARGET = 3
MAX_MINER_TARGET = 9
DECISION_INTERVAL = 1.0
MINER_HUNT_RADIUS = px(520)
DEFEND_RADIUS = px(520)
CASTLE_DEFEND_RADIUS = px(1800)
ENGAGE_RADIUS = px(640)
PUSH_ARMY_SIZE = 6
CAPTURE_RADIUS = px(4000)
RAID_REACH = px(120)
RAID_SQUAD_SIZE = 2
RAID_INTERVAL = 15.0
MINER_GUARD_SIZE = 2
HELP_CALL_CHANCE = 0.6
HELP_SQUAD_SIZE = 2
CAPTURE_SWORDS = 2
MAX_ATTACKERS_PER_UNIT = 3
MAX_ATTACKERS_PER_BUILDING = 4
SIEGE_SQUAD_SIZE = 3
RAIDERS_SQUAD_SIZE = 2
HOLD_SQUAD_SIZE = 2
FORWARD_HOLD_DIST = px(1200)
RAID_COOLDOWN_INITIAL = 8.0
KITE_DIST = 2.5                     # 弓箭手和目标贴得比这更近就往后退


@dataclass
class GoldMine:
    cell: Point
    pos: tuple[float, float]


@dataclass
class Tower:
    cell: Point
    pos: tuple[float, float]
    team: int = -1                    # -1 中立，1 归 AI
    garrison: list[int] = field(default_factory=list)

    @property
    def entrance(self) -> tuple[float, float]:
        # 塔楼占地会挡住塔心，出兵/进塔的入口在塔心下方
        return (self.pos[0], self.pos[1] + 2.0)


@dataclass
class HomeBase:
    team: int
    pos: tuple[float, float]
    hp: float = HOME_MAX_HP
    max_hp: float = HOME_MAX_HP

    @property
    def alive(self) -> bool:
        return self.hp > 0.0


@dataclass
class Unit:
    uid: int
    team: int                         # 0 玩家，1 AI
    kind: str                         # "miner" / "sword" / "archer"
    pos: tuple[float, float]
    hp: float
    max_hp: float
    speed: float
    attack_range: float
    damage: float
    can_mine: bool
    can_attack: bool
    target: Unit | HomeBase | None = None
    mine: GoldMine | None = None
    capture_tower: Tower | None = None
    move_goal: tuple[float, float] | None = None
    path: list[tuple[float, float]] = field(default_factory=list)
    last_repath_goal: tuple[float, float] | None = None
    repath_timer: float = 0.0
    entering: bool = False
    raid_squad: bool = False
    alive: bool = True

    @property
    def team_name(self) -> str:
        return "玩家" if self.team == 0 else "AI"


class AIController:
    """AI 老家（城堡）自己的“大脑”。"""

    def __init__(self, battlefield: "Battlefield"):
        self.field = battlefield
        self.gold = float(STARTING_GOLD)
        self.decision_timer = 0.6
        self.raid_cooldown = RAID_COOLDOWN_INITIAL
        self.help_cooldown = 0.0
        self.production: tuple[str, float] | None = None
        self.was_pushing = False

    # ---------- 主循环 ----------

    def update(self, dt: float) -> None:
        if self.production is not None:
            kind, remaining = self.production
            remaining -= dt
            if remaining <= 0.0:
                spawn = self.field.ai_home.pos[0], self.field.ai_home.pos[1] + 2.0
                self.field.spawn_unit(1, kind, spawn)
                self.log(f"{UNIT_NAMES[kind]} 生产完成，出塔")
                self.production = None
            else:
                self.production = (kind, remaining)

        self.raid_cooldown = max(0.0, self.raid_cooldown - dt)
        self.help_cooldown = max(0.0, self.help_cooldown - dt)
        self.decision_timer -= dt
        if self.decision_timer > 0.0:
            return
        self.decision_timer = DECISION_INTERVAL
        self.assign_mining()
        self.assign_combat()
        self.maybe_produce()

    def log(self, message: str) -> None:
        self.field.log(message)

    # ---------- 经济与生产 ----------

    def maybe_produce(self) -> None:
        if self.production is not None:
            return
        miners = len(self.field.team_units(1, "miner"))
        desired = self.desired_miner_count()
        threatened = self.under_threat()
        # 被压制且没有防守兵力时，先攒钱出战斗单位。
        # 否则会出现“矿工刚出塔就被杀，AI 一直补矿工”的死循环。
        if threatened and self.combat_count() < 2:
            preferred = self.choose_combat_type()
            if self.gold >= COSTS[preferred]:
                self.start_production(preferred)
            return
        if miners < desired and (not threatened or miners < MINER_TARGET):
            if self.gold >= COSTS["miner"]:
                self.start_production("miner")
                return
            if miners == 0:
                return
        preferred = self.choose_combat_type()
        if self.gold >= COSTS[preferred]:
            self.start_production(preferred)

    def start_production(self, kind: str) -> bool:
        if self.production is not None or self.gold < COSTS[kind]:
            return False
        self.gold -= COSTS[kind]
        self.production = (kind, PRODUCE_TIMES[kind])
        self.log(f"生产 {UNIT_NAMES[kind]}（-{COSTS[kind]} 金）")
        return True

    def desired_miner_count(self) -> int:
        """自家半场矿越多越值得扩矿，但扩矿速度跟着兵力走。"""
        own_mines = sum(
            1 for mine in self.field.mines if not self.is_player_side_mine(mine)
        )
        by_mines = MINER_TARGET + own_mines // 3
        by_army = MINER_TARGET + self.combat_count() // 2 + 1
        return max(MINER_TARGET, min(MAX_MINER_TARGET, min(by_mines, by_army)))

    def under_threat(self) -> bool:
        """玩家战斗单位是否已经压到自家矿工或老家附近。"""
        my_miners = self.field.team_units(1, "miner")
        for enemy in self.field.player_units():
            if not enemy.can_attack:
                continue
            if math.dist(enemy.pos, self.field.ai_home.pos) <= DEFEND_RADIUS:
                return True
            for miner in my_miners:
                if math.dist(enemy.pos, miner.pos) <= DEFEND_RADIUS:
                    return True
        return False

    def choose_combat_type(self) -> str:
        """近战 : 远程保持约 2:1，同时根据玩家阵容反制。"""
        swords = len(self.field.team_units(1, "sword"))
        archers = len(self.field.team_units(1, "archer"))
        enemy_swords = len(self.field.team_units(0, "sword"))
        enemy_archers = len(self.field.team_units(0, "archer"))
        # 先保证有 2 个近战前排，否则纯远程会被剑士贴脸砍光
        if swords < 2:
            return "sword"
        if enemy_archers > enemy_swords + 1:
            return "sword"     # 对面远程多，多出近战贴身
        if enemy_swords > enemy_archers + 1:
            return "archer"    # 对面近战多，多出远程风筝
        if archers * 2 < swords:
            return "archer"
        return "sword"

    def combat_count(self) -> int:
        return sum(1 for unit in self.field.team_units(1) if unit.can_attack)

    # ---------- 矿工 ----------

    def is_player_side_mine(self, mine: GoldMine) -> bool:
        return math.dist(mine.pos, self.field.player_home.pos) < math.dist(
            mine.pos, self.field.ai_home.pos
        )

    def assign_mining(self) -> None:
        """优先挖自家半场的矿，自家矿都占了才去玩家半场抢。"""
        miners = self.field.team_units(1, "miner")
        claimed = {id(miner.mine) for miner in miners if miner.mine is not None}
        own_side_free = sum(
            1 for mine in self.field.mines
            if id(mine) not in claimed and not self.is_player_side_mine(mine)
        )
        for miner in miners:
            if miner.mine is not None:
                continue
            if not self.unit_idle(miner):
                continue
            prefer_player_side = own_side_free <= 0
            candidates = [
                mine for mine in self.field.mines
                if id(mine) not in claimed
                and (self.is_player_side_mine(mine) == prefer_player_side)
            ]
            candidates.sort(key=lambda mine: math.dist(miner.pos, mine.pos))
            fallback = [
                mine for mine in self.field.mines
                if id(mine) not in claimed and mine not in candidates
            ]
            fallback.sort(key=lambda mine: math.dist(miner.pos, mine.pos))
            for mine in candidates + fallback:
                if id(mine) in claimed:
                    continue
                self.field.order_mine(miner, mine)
                claimed.add(id(mine))
                if not self.is_player_side_mine(mine):
                    own_side_free -= 1
                break

    # ---------- 战斗 ----------

    def assign_combat(self) -> None:
        my_miners = self.field.team_units(1, "miner")
        combat = [unit for unit in self.field.team_units(1) if unit.can_attack]
        pushing = len(combat) >= PUSH_ARMY_SIZE
        if pushing != self.was_pushing:
            self.log("兵力攒够，开始向玩家半场推进！" if pushing
                     else "兵力不足，退回防守和发展")
            self.was_pushing = pushing

        self.purge_capture_meta(combat)
        capture_tower = self.pick_neutral_tower() if pushing else None
        capture_need = 0
        if capture_tower is not None:
            en_route = sum(
                1 for unit in combat
                if unit.capture_tower is capture_tower and not unit.entering
            )
            capture_need = max(
                0, CAPTURE_UNITS - len(capture_tower.garrison) - en_route
            )

        if not pushing:
            self.maybe_send_raid(combat)
            self.maybe_call_help(combat)

        guards = siege = raiders = holders = 0
        for unit in combat:
            if not self.unit_idle(unit):
                continue

            target = self.pick_target(unit, my_miners)
            if target is not None:
                self.field.order_attack(unit, target)
                continue

            if capture_tower is not None:
                wanted = self.capture_wanted_type(capture_tower, combat)
                if capture_need > 0 and (wanted == "" or unit.kind == wanted):
                    self.field.order_capture(unit, capture_tower)
                    capture_need -= 1
                    continue
                # 占领队伍还缺指定兵种：先留着待命，别把剑士全派去别处
                if capture_need > 0 and wanted != "" and unit.kind != wanted:
                    continue

            if pushing:
                if siege < SIEGE_SQUAD_SIZE:
                    self.field.order_attack(unit, self.field.player_home)
                    siege += 1
                    continue
                if raiders < RAIDERS_SQUAD_SIZE:
                    hunted = self.field.nearest_player_miner(unit.pos)
                    if hunted is not None:
                        self.field.order_attack(unit, hunted)
                        raiders += 1
                        continue
                    raid_dest = self.raid_point(unit)
                    if math.dist(unit.pos, raid_dest) > RAID_REACH:
                        self.field.order_move(unit, raid_dest)
                        raiders += 1
                        continue
                if holders < HOLD_SQUAD_SIZE:
                    hold_dest = self.forward_hold_point(holders)
                    holders += 1
                    if math.dist(unit.pos, hold_dest) > RAID_REACH:
                        self.field.order_move(unit, hold_dest)
                    continue
                rally = self.rally_point()
                if math.dist(unit.pos, rally) > RAID_REACH:
                    self.field.order_move(unit, rally)
                continue

            # 不推进时：2 个兵守矿工，2 个兵去前哨，其余在城堡门口集结
            if guards < MINER_GUARD_SIZE:
                guard_dest = self.guard_point(my_miners, guards)
                if guard_dest is not None:
                    guards += 1
                    if math.dist(unit.pos, guard_dest) > RAID_REACH:
                        self.field.order_move(unit, guard_dest)
                    continue
            if holders < HOLD_SQUAD_SIZE:
                hold_dest = self.forward_hold_point(holders)
                holders += 1
                if math.dist(unit.pos, hold_dest) > RAID_REACH:
                    self.field.order_move(unit, hold_dest)
                continue
            rally = self.rally_point()
            if math.dist(unit.pos, rally) > RAID_REACH:
                self.field.order_move(unit, rally)

    def unit_idle(self, unit: Unit) -> bool:
        if unit.target is not None or unit.mine is not None:
            return False
        if unit.capture_tower is not None:
            return False
        if unit.move_goal is not None and math.dist(unit.pos, unit.move_goal) > 0.5:
            return False
        return True

    def pick_neutral_tower(self) -> Tower | None:
        best: Tower | None = None
        best_dist = CAPTURE_RADIUS
        for tower in self.field.towers:
            if tower.team != -1:
                continue
            dist = math.dist(self.field.ai_home.pos, tower.pos)
            if dist <= best_dist:
                best = tower
                best_dist = dist
        return best

    def capture_wanted_type(self, tower: Tower, combat: list[Unit]) -> str:
        planned: dict[str, int] = {}
        for uid in tower.garrison:
            unit = self.field.unit_by_id(uid)
            if unit is not None:
                planned[unit.kind] = planned.get(unit.kind, 0) + 1
        for unit in combat:
            if unit.capture_tower is tower and not unit.entering:
                planned[unit.kind] = planned.get(unit.kind, 0) + 1
        if planned.get("archer", 0) == 0 and self.has_idle_type(combat, "archer"):
            return "archer"
        if planned.get("sword", 0) < CAPTURE_SWORDS and self.has_idle_type(combat, "sword"):
            return "sword"
        return ""

    def has_idle_type(self, combat: list[Unit], kind: str) -> bool:
        return any(unit.kind == kind and self.unit_idle(unit) for unit in combat)

    def purge_capture_meta(self, combat: list[Unit]) -> None:
        for unit in combat:
            if unit.capture_tower is not None and unit.capture_tower.team != -1:
                unit.capture_tower = None
                unit.entering = False

    def pick_target(self, unit: Unit, my_miners: list[Unit]) -> Unit | HomeBase | None:
        """目标优先级：救矿工 > 老家附近入侵者 > 杀玩家矿工 > 附近单位 > 建筑。"""
        enemies = self.field.player_units()

        # 1. 玩家单位贴近自家矿工：先救矿工
        best: Unit | None = None
        best_dist = math.inf
        for enemy in enemies:
            if self.target_saturated(enemy):
                continue
            if any(math.dist(enemy.pos, miner.pos) <= DEFEND_RADIUS for miner in my_miners):
                dist = math.dist(unit.pos, enemy.pos)
                if dist < best_dist:
                    best = enemy
                    best_dist = dist
        if best is not None:
            return best

        # 2. 玩家战斗单位压进老家周围：主动接敌
        best = None
        best_dist = math.inf
        for enemy in enemies:
            if not enemy.can_attack or self.target_saturated(enemy):
                continue
            if math.dist(enemy.pos, self.field.ai_home.pos) > CASTLE_DEFEND_RADIUS:
                continue
            dist = math.dist(unit.pos, enemy.pos)
            if dist < best_dist:
                best = enemy
                best_dist = dist
        if best is not None:
            return best

        # 3. 主动猎杀附近的玩家矿工
        best = None
        best_dist = math.inf
        for enemy in enemies:
            if not enemy.can_mine or self.target_saturated(enemy):
                continue
            dist = math.dist(unit.pos, enemy.pos)
            if dist <= MINER_HUNT_RADIUS and dist < best_dist:
                best = enemy
                best_dist = dist
        if best is not None:
            return best

        # 4. 接战半径内的普通单位：距离相近时优先收割残血
        best = None
        best_score = math.inf
        for enemy in enemies:
            if self.target_saturated(enemy):
                continue
            dist = math.dist(unit.pos, enemy.pos)
            if dist > ENGAGE_RADIUS:
                continue
            score = dist + self.hp_ratio(enemy) * px(150)
            if score < best_score:
                best = enemy
                best_score = score
        if best is not None:
            return best

        # 5. 附近没有敌军时，顺手拆玩家建筑
        home = self.field.player_home
        if home.alive and not self.target_saturated(home, building=True):
            dist = math.dist(unit.pos, home.pos)
            if dist <= ENGAGE_RADIUS:
                score = dist + self.hp_ratio(home) * px(150)
                if score < best_score:
                    return home
        return None

    def target_saturated(self, target: Unit | HomeBase, building: bool = False) -> bool:
        cap = MAX_ATTACKERS_PER_BUILDING if building else MAX_ATTACKERS_PER_UNIT
        assigned = sum(
            1 for unit in self.field.team_units(1) if unit.target is target
        )
        return assigned >= cap

    @staticmethod
    def hp_ratio(target: Unit | HomeBase) -> float:
        if target.max_hp <= 0.0:
            return 1.0
        return max(0.0, min(1.0, target.hp / target.max_hp))

    def maybe_send_raid(self, combat: list[Unit]) -> None:
        """派小股部队去切玩家矿工；没有矿工可切就压向玩家半场。"""
        if self.raid_cooldown > 0.0:
            return
        for unit in combat:
            if unit.raid_squad and self.unit_idle(unit):
                unit.raid_squad = False
        active = sum(1 for unit in combat if unit.raid_squad)
        if active >= RAID_SQUAD_SIZE:
            return
        idle = [
            unit for unit in combat
            if self.unit_idle(unit) and not unit.raid_squad
        ]
        if not idle:
            return
        idle.sort(key=lambda unit: math.dist(unit.pos, self.field.player_home.pos))
        sent = 0
        for unit in idle:
            if active + sent >= RAID_SQUAD_SIZE:
                break
            target = self.field.nearest_player_miner(unit.pos)
            if target is not None:
                self.field.order_attack(unit, target)
            else:
                dest = self.raid_point(unit)
                if math.dist(unit.pos, dest) <= RAID_REACH:
                    continue
                self.field.order_move(unit, dest)
            unit.raid_squad = True
            sent += 1
        if sent > 0:
            self.raid_cooldown = RAID_INTERVAL
            self.log(f"派出 {sent} 人袭扰小队，去切玩家矿工")

    def maybe_call_help(self, combat: list[Unit]) -> None:
        """自家矿工被玩家矿工贴近偷矿时，大概率叫队友来打。"""
        if self.help_cooldown > 0.0:
            return
        intruder = self.intruding_player_miner()
        if intruder is None:
            return
        if self.field.rng.random() > HELP_CALL_CHANCE:
            self.help_cooldown = 2.0
            return
        idle = [
            unit for unit in combat
            if self.unit_idle(unit) and not unit.raid_squad
        ]
        idle.sort(key=lambda unit: math.dist(unit.pos, intruder.pos))
        sent = 0
        for unit in idle:
            if sent >= HELP_SQUAD_SIZE:
                break
            self.field.order_attack(unit, intruder)
            sent += 1
        if sent > 0:
            self.help_cooldown = 8.0
            self.log(f"发现玩家矿工偷矿，叫来 {sent} 个队友支援")

    def intruding_player_miner(self) -> Unit | None:
        best: Unit | None = None
        best_dist = math.inf
        for enemy in self.field.player_units():
            if not enemy.can_mine:
                continue
            for miner in self.field.team_units(1, "miner"):
                dist = math.dist(enemy.pos, miner.pos)
                if dist <= DEFEND_RADIUS and dist < best_dist:
                    best = enemy
                    best_dist = dist
        return best

    # ---------- 集结点 ----------

    def rally_point(self) -> tuple[float, float]:
        return (self.field.ai_home.pos[0], self.field.ai_home.pos[1] + 2.0)

    def forward_hold_point(self, slot: int) -> tuple[float, float]:
        """前哨点：自家半场最靠近玩家基地的金矿附近，多人左右错开。"""
        player_base = self.field.player_home.pos
        direction = (
            player_base[0] - self.field.ai_home.pos[0],
            player_base[1] - self.field.ai_home.pos[1],
        )
        length = math.hypot(*direction)
        if length < 1.0:
            direction = (-1.0, 0.0)
        else:
            direction = (direction[0] / length, direction[1] / length)
        anchor = (
            self.field.ai_home.pos[0] + direction[0] * FORWARD_HOLD_DIST,
            self.field.ai_home.pos[1] + direction[1] * FORWARD_HOLD_DIST,
        )
        best_dist = math.inf
        for mine in self.field.mines:
            if self.is_player_side_mine(mine):
                continue
            dist = math.dist(mine.pos, player_base)
            if dist < best_dist:
                best_dist = dist
                anchor = mine.pos
        side = (-direction[1], direction[0])
        offset = (slot - (HOLD_SQUAD_SIZE - 1) * 0.5) * px(90)
        return (anchor[0] + side[0] * offset, anchor[1] + side[1] * offset)

    def guard_point(
        self, my_miners: list[Unit], slot: int
    ) -> tuple[float, float] | None:
        """护卫点：离玩家半场最近的自家矿工外侧。"""
        if not my_miners:
            return None
        player_base = self.field.player_home.pos
        target = min(
            my_miners, key=lambda miner: math.dist(miner.pos, player_base)
        )
        away = (target.pos[0] - player_base[0], target.pos[1] - player_base[1])
        length = math.hypot(*away)
        if length < 1.0:
            away = (0.0, 1.0)
        else:
            away = (away[0] / length, away[1] / length)
        side = (-away[1], away[0])
        return (
            target.pos[0] + away[0] * px(70) + side[0] * slot * px(45),
            target.pos[1] + away[1] * px(70) + side[1] * slot * px(45),
        )

    def raid_point(self, unit: Unit) -> tuple[float, float]:
        """没有具体目标时，压向玩家半场最近的一座金矿。"""
        player_base = self.field.player_home.pos
        best = player_base
        best_dist = math.inf
        for mine in self.field.mines:
            if math.dist(mine.pos, player_base) >= math.dist(mine.pos, unit.pos):
                continue
            dist = math.dist(unit.pos, mine.pos)
            if dist < best_dist:
                best = mine.pos
                best_dist = dist
        return best


class PlayerController:
    """一个很简化的玩家：挖矿，并在固定时间点去 AI 半场试探。"""

    def __init__(self, battlefield: "Battlefield"):
        self.field = battlefield
        self.raid_sent = False
        self.steal_sent = False
        self.return_sent = False
        self.returning = False

    def update(self, dt: float) -> None:
        field = self.field

        if not self.raid_sent and field.time >= 8.0:
            swords = [unit for unit in field.player_units() if unit.kind == "sword"]
            if swords:
                # 只派 1 个剑士去试探，留 1 个守家
                field.order_move(swords[0], field.ai_forward_point())
                field.log("玩家剑士向 AI 半场推进（触发 AI 防御）")
                self.raid_sent = True

        if not self.return_sent and field.time >= 35.0:
            swords = [unit for unit in field.player_units() if unit.kind == "sword"]
            for unit in swords:
                field.order_move(
                    unit, (field.player_home.pos[0], field.player_home.pos[1] + 2.0)
                )
            if swords:
                field.log("玩家剑士撤回老家（AI 获得恢复时间）")
            self.return_sent = True
            self.returning = True

        if self.returning:
            swords = [unit for unit in field.player_units() if unit.kind == "sword"]
            if all(
                math.dist(unit.pos, field.player_home.pos) <= 3.0 for unit in swords
            ):
                self.returning = False

        if not self.steal_sent and field.time >= 18.0:
            miners = field.team_units(0, "miner")
            if miners:
                mine = field.ai_forward_mine()
                if mine is not None:
                    field.order_mine(miners[0], mine)
                    field.log("玩家矿工去 AI 半场偷矿（触发 AI 叫队友）")
                    self.steal_sent = True

        for unit in field.player_units():
            if not unit.can_attack:
                continue
            if self.returning:
                continue  # 撤退途中不再主动接敌
            if unit.target is not None and not field.target_alive(unit.target):
                unit.target = None
            if unit.target is not None:
                continue
            enemy = field.nearest_ai_unit(unit.pos, 8.0)
            if enemy is not None:
                field.order_attack(unit, enemy)
            elif unit.move_goal is None and math.dist(
                unit.pos, field.ai_home.pos
            ) <= 4.0:
                field.order_attack(unit, field.ai_home)


class Battlefield:
    def __init__(self, game_map: GeneratedMap):
        self.map = game_map
        self.pathfinder = GridPathfinder(game_map)
        self.rng = random.Random(game_map.seed ^ 0x5EED)
        self.time = 0.0
        self.over = False
        self.winner: int | None = None
        self.events: list[str] = []
        self.units: list[Unit] = []
        self._next_uid = 1
        self.player_gold = float(STARTING_GOLD)

        self.mines = [
            GoldMine(cell, (cell[0] + 0.5, cell[1] + 0.5))
            for cell in sorted(game_map.mine_cells)
        ]
        self.towers = [
            Tower(cell, (cell[0] + 0.5, cell[1] + 0.5))
            for cell in game_map.neutral_towers
        ]
        player_cell = game_map.castles["player"]
        enemy_cell = game_map.castles["enemy"]
        self.player_home = HomeBase(0, (player_cell[0] + 0.5, player_cell[1] + 0.5))
        self.ai_home = HomeBase(1, (enemy_cell[0] + 0.5, enemy_cell[1] + 0.5))

        self.ai = AIController(self)
        self.player = PlayerController(self)
        self._spawn_initial_units()

    # ---------- 单位与查询 ----------

    def _spawn_initial_units(self) -> None:
        base = self.player_home.pos
        for i in range(3):
            pos = (base[0] - 1.5 + i, base[1] + 2.5)
            miner = self.spawn_unit(0, "miner", pos)
            candidates = sorted(
                self.mines, key=lambda mine: math.dist(mine.pos, self.player_home.pos)
            )
            if candidates:
                miner.mine = candidates[i % len(candidates)]
        for i in range(2):
            self.spawn_unit(0, "sword", (base[0] + 1.5 + i, base[1] + 3.0))

    def spawn_unit(
        self, team: int, kind: str, pos: tuple[float, float]
    ) -> Unit:
        stats = UNIT_STATS[kind]
        cell = (math.floor(pos[0]), math.floor(pos[1]))
        walkable = self.pathfinder._closest_walkable(cell, 6)
        if walkable is not None:
            pos = (walkable[0] + 0.5, walkable[1] + 0.5)
        unit = Unit(
            uid=self._next_uid,
            team=team,
            kind=kind,
            pos=pos,
            hp=float(stats["hp"]),
            max_hp=float(stats["hp"]),
            speed=float(stats["speed"]),
            attack_range=float(stats["attack_range"]),
            damage=float(stats["damage"]),
            can_mine=bool(stats["can_mine"]),
            can_attack=bool(stats["can_attack"]),
        )
        self._next_uid += 1
        self.units.append(unit)
        return unit

    def unit_by_id(self, uid: int) -> Unit | None:
        for unit in self.units:
            if unit.uid == uid:
                return unit
        return None

    def team_units(self, team: int, kind: str | None = None) -> list[Unit]:
        return [
            unit for unit in self.units
            if unit.alive and unit.team == team and (kind is None or unit.kind == kind)
        ]

    def player_units(self) -> list[Unit]:
        return self.team_units(0)

    def ai_units(self) -> list[Unit]:
        return self.team_units(1)

    def nearest_player_miner(self, pos: tuple[float, float]) -> Unit | None:
        miners = [unit for unit in self.player_units() if unit.can_mine]
        if not miners:
            return None
        return min(miners, key=lambda unit: math.dist(pos, unit.pos))

    def nearest_ai_unit(self, pos: tuple[float, float], radius: float) -> Unit | None:
        best: Unit | None = None
        best_dist = radius
        for unit in self.ai_units():
            dist = math.dist(pos, unit.pos)
            if dist <= best_dist:
                best = unit
                best_dist = dist
        return best

    def ai_forward_mine(self) -> GoldMine | None:
        own = [mine for mine in self.mines if not self.ai.is_player_side_mine(mine)]
        if not own:
            return None
        return min(own, key=lambda mine: math.dist(mine.pos, self.player_home.pos))

    def ai_forward_point(self) -> tuple[float, float]:
        mine = self.ai_forward_mine()
        if mine is not None:
            return mine.pos
        return (
            (self.player_home.pos[0] + self.ai_home.pos[0]) / 2.0,
            (self.player_home.pos[1] + self.ai_home.pos[1]) / 2.0,
        )

    # ---------- 命令 ----------

    def order_attack(self, unit: Unit, target: Unit | HomeBase) -> None:
        unit.target = target
        unit.mine = None
        unit.capture_tower = None
        unit.move_goal = None
        unit.entering = False
        unit.path.clear()
        unit.last_repath_goal = None
        unit.repath_timer = 0.0

    def order_move(self, unit: Unit, goal: tuple[float, float]) -> None:
        unit.target = None
        unit.mine = None
        unit.capture_tower = None
        unit.entering = False
        unit.move_goal = goal
        unit.path.clear()
        unit.last_repath_goal = None
        unit.repath_timer = 0.0

    def order_mine(self, unit: Unit, mine: GoldMine) -> None:
        unit.target = None
        unit.capture_tower = None
        unit.entering = False
        unit.mine = mine
        unit.move_goal = None
        unit.path.clear()
        unit.last_repath_goal = None
        unit.repath_timer = 0.0

    def order_capture(self, unit: Unit, tower: Tower) -> None:
        unit.target = None
        unit.mine = None
        unit.move_goal = None
        unit.capture_tower = tower
        unit.entering = False
        unit.path.clear()
        unit.last_repath_goal = None
        unit.repath_timer = 0.0

    # ---------- 模拟主循环 ----------

    def log(self, message: str) -> None:
        self.events.append(f"[{self.time:5.1f}s] {message}")

    def run(self, seconds: float) -> None:
        dt = 0.1
        while self.time < seconds and not self.over:
            self.time += dt
            self.ai.update(dt)
            self.player.update(dt)
            for unit in list(self.units):
                if unit.alive:
                    self.update_unit(unit, dt)
            self.accrue_income(dt)
            self.cleanup()
        self.print_report()

    def update_unit(self, unit: Unit, dt: float) -> None:
        if unit.target is not None and not self.target_alive(unit.target):
            unit.target = None

        desired: tuple[float, float] | None = None
        reach = 0.0
        if unit.target is not None:
            desired = self.target_pos(unit.target)
            reach = unit.attack_range + self.target_radius(unit.target)
        elif unit.mine is not None:
            desired = unit.mine.pos
            reach = 1.0
        elif unit.capture_tower is not None and not unit.entering:
            desired = unit.capture_tower.entrance
            reach = 1.0
        elif unit.move_goal is not None:
            desired = unit.move_goal
            reach = 0.35

        if desired is not None:
            dist = math.dist(unit.pos, desired)
            if dist > reach:
                self.move_towards(unit, desired, dt)
            else:
                unit.path.clear()
                unit.last_repath_goal = None
                if unit.capture_tower is not None and not unit.entering:
                    self.enter_tower(unit)
                if unit.move_goal is not None and math.dist(unit.pos, unit.move_goal) <= reach:
                    unit.move_goal = None
                # 弓箭手面对近战贴脸时边打边退，别站桩挨砍
                if (
                    unit.kind == "archer"
                    and isinstance(unit.target, Unit)
                    and dist < KITE_DIST
                ):
                    self.kite(unit, unit.target.pos, dt)

        if unit.target is None or not self.target_alive(unit.target):
            return
        if math.dist(unit.pos, self.target_pos(unit.target)) <= (
            unit.attack_range + self.target_radius(unit.target) + 0.01
        ):
            self.deal_damage(unit, unit.target, unit.damage * dt)

    def kite(
        self, unit: Unit, threat_pos: tuple[float, float], dt: float
    ) -> None:
        """远程单位向后小步移动，同时保持在同一层地形上。"""
        dx = unit.pos[0] - threat_pos[0]
        dy = unit.pos[1] - threat_pos[1]
        length = math.hypot(dx, dy)
        if length < 1e-6:
            return
        step = unit.speed * dt
        new_pos = (
            unit.pos[0] + dx / length * step,
            unit.pos[1] + dy / length * step,
        )
        cell = (math.floor(new_pos[0]), math.floor(new_pos[1]))
        old_cell = (math.floor(unit.pos[0]), math.floor(unit.pos[1]))
        if not self.pathfinder.walkable(cell):
            return
        if self.pathfinder.high(cell) != self.pathfinder.high(old_cell):
            return
        unit.pos = new_pos

    def move_towards(
        self, unit: Unit, desired: tuple[float, float], dt: float
    ) -> None:
        unit.repath_timer = max(0.0, unit.repath_timer - dt)
        need_repath = not unit.path
        if (
            unit.last_repath_goal is not None
            and math.dist(desired, unit.last_repath_goal) > 1.5
        ):
            need_repath = True
        if need_repath and unit.repath_timer <= 0.0:
            unit.path = self.pathfinder.find_path(unit.pos, desired)
            unit.last_repath_goal = desired
            unit.repath_timer = 0.8
            if not unit.path:
                unit.repath_timer = 0.5
                return

        budget = unit.speed * dt
        while budget > 0.0 and unit.path:
            waypoint = unit.path[0]
            dist = math.dist(unit.pos, waypoint)
            if dist <= 1e-6:
                unit.path.pop(0)
                continue
            if dist <= budget:
                unit.pos = waypoint
                unit.path.pop(0)
                budget -= dist
            else:
                unit.pos = (
                    unit.pos[0] + (waypoint[0] - unit.pos[0]) / dist * budget,
                    unit.pos[1] + (waypoint[1] - unit.pos[1]) / dist * budget,
                )
                budget = 0.0
        if not unit.path and math.dist(unit.pos, desired) > 0.5:
            unit.repath_timer = min(unit.repath_timer, 0.05)

    def enter_tower(self, unit: Unit) -> None:
        tower = unit.capture_tower
        if tower is None or unit.entering:
            return
        if tower.team != -1:
            unit.capture_tower = None
            return
        unit.entering = True
        if unit.uid not in tower.garrison:
            tower.garrison.append(unit.uid)
        self.log(f"AI {UNIT_NAMES[unit.kind]}进入塔楼（{len(tower.garrison)}/{CAPTURE_UNITS}）")
        if len(tower.garrison) >= CAPTURE_UNITS and tower.team == -1:
            tower.team = 1
            self.log("AI 占领中立塔楼，开始持续产金")
            for uid in list(tower.garrison):
                occupant = self.unit_by_id(uid)
                if occupant is not None:
                    occupant.capture_tower = None
                    occupant.entering = False
                    occupant.move_goal = None
                    occupant.pos = (
                        tower.entrance[0] + self.rng.uniform(-1.0, 1.0),
                        tower.entrance[1] + 1.0 + self.rng.uniform(-0.3, 0.3),
                    )
            tower.garrison.clear()

    def accrue_income(self, dt: float) -> None:
        for unit in self.units:
            if not unit.alive or unit.mine is None:
                continue
            if math.dist(unit.pos, unit.mine.pos) > 1.2:
                continue
            if unit.team == 0:
                self.player_gold += MINER_INCOME * dt
            else:
                self.ai.gold += MINER_INCOME * dt
        for tower in self.towers:
            if tower.team == 1:
                self.ai.gold += TOWER_INCOME * dt

    def deal_damage(
        self, attacker: Unit, target: Unit | HomeBase, amount: float
    ) -> None:
        if amount <= 0.0:
            return
        target.hp = max(0.0, target.hp - amount)
        if target.hp > 0.0:
            return
        if isinstance(target, Unit):
            target.alive = False
            self.log(f"{target.team_name}{UNIT_NAMES[target.kind]}阵亡")
        else:
            self.over = True
            self.winner = attacker.team
            self.log(
                "玩家老家被摧毁，AI 获胜！" if target.team == 0
                else "AI 老家被摧毁，玩家获胜！"
            )

    def cleanup(self) -> None:
        self.units = [unit for unit in self.units if unit.alive]
        for unit in self.units:
            if unit.target is not None and not self.target_alive(unit.target):
                unit.target = None

    @staticmethod
    def target_alive(target: Unit | HomeBase) -> bool:
        return target.alive

    @staticmethod
    def target_pos(target: Unit | HomeBase) -> tuple[float, float]:
        return target.pos

    @staticmethod
    def target_radius(target: Unit | HomeBase) -> float:
        return HOME_RADIUS if isinstance(target, HomeBase) else TARGET_RADIUS

    # ---------- 结算 ----------

    def render_units(self) -> str:
        grid = [list(line) for line in self.map.render().splitlines()]
        for unit in self.units:
            if not unit.alive:
                continue
            x = math.floor(unit.pos[0])
            y = math.floor(unit.pos[1])
            if not (0 <= y < len(grid) and 0 <= x < len(grid[y])):
                continue
            if unit.team == 1:
                ch = "m" if unit.kind == "miner" else "a"
            else:
                ch = "p" if unit.kind == "miner" else "P"
            grid[y][x] = ch
        for tower in self.towers:
            if tower.team == 1:
                grid[tower.cell[1]][tower.cell[0]] = "T"
        return "\n".join("".join(row) for row in grid)

    def print_report(self) -> None:
        print(f"seed = {self.map.seed}    模拟时长 = {self.time:.1f}s")
        print("=" * 72)
        print("AI 决策日志：")
        for event in self.events:
            print("  " + event)
        print("=" * 72)
        ai_miners = len(self.team_units(1, "miner"))
        ai_combat = len([unit for unit in self.team_units(1) if unit.can_attack])
        player_miners = len(self.team_units(0, "miner"))
        player_combat = len([unit for unit in self.team_units(0) if unit.can_attack])
        captured = sum(1 for tower in self.towers if tower.team == 1)
        print("最终状态：")
        print(f"  AI    ：金币 {int(self.ai.gold):4d}  矿工 {ai_miners}  "
              f"战斗单位 {ai_combat}  占领塔楼 {captured}/{len(self.towers)}  "
              f"老家 HP {int(self.ai_home.hp)}")
        print(f"  玩家  ：金币 {int(self.player_gold):4d}  矿工 {player_miners}  "
              f"战斗单位 {player_combat}  老家 HP {int(self.player_home.hp)}")
        if self.winner is None:
            print("  结果  ：时间到，双方都还没拆掉对方老家")
        else:
            print(f"  结果  ：{'AI' if self.winner == 1 else '玩家'}获胜")
        print("\n战场（m/a = AI 矿工/战斗单位，p/P = 玩家矿工/战斗单位）：")
        print(self.render_units())


def main() -> None:
    parser = argparse.ArgumentParser(description="RTS AI 决策模拟")
    parser.add_argument("--width", type=int, default=60, help="地图宽（格）")
    parser.add_argument("--height", type=int, default=60, help="地图高（格）")
    parser.add_argument("--seed", type=int, default=None, help="随机种子")
    parser.add_argument("--seconds", type=float, default=180.0, help="模拟时长（秒）")
    args = parser.parse_args()

    game_map = generate_map(args.width, args.height, args.seed)
    battlefield = Battlefield(game_map)
    battlefield.run(args.seconds)


if __name__ == "__main__":
    main()
