"""

和原版一致的核心规则：

- 高台和地面是两层，只有楼梯能把两层连起来；
- 对角线移动要求两侧正交格都可走，不能贴角穿墙；
- 水面可走但代价 ×2；紧贴障碍的格子代价 ×1.6，让单位尽量走开阔地；
- 其他单位可以临时作为动态障碍；如果它们把路彻底堵死，会忽略它们再找一次；
- 目标不可达时退而求其次，走到离目标最近的可达格，而不是直线撞墙；
- 找到的折线会做“拉直”（string pulling），得到更自然、更少拐弯的路径。

运行：
    python astar_pathfinding.py --seed 1
    python astar_pathfinding.py --seed 42 --width 80 --height 80
"""

from __future__ import annotations

import argparse
import heapq
import math
from collections import deque
from typing import Iterable, Iterator

from map_generation import DIRS4, DIRS8, GeneratedMap, Point, generate_map

# 与 pathfinder.gd 保持一致的权重
WATER_WEIGHT = 2.0
NEAR_OBSTACLE_WEIGHT = 1.6
# 拉直路径时单段最长距离（格），太长会退化成大量采样
MAX_PULL_DIST = 8.0
# 拉直时给单位半径留的余量（格）。原版 34 像素 / 64 像素格 ≈ 0.53
PATH_CLEARANCE = 0.55
# 线段采样步长（格）
SAMPLE_STEP = 0.2

SQRT2 = math.sqrt(2.0)


class GridPathfinder:
    """建立在 GeneratedMap 上的 A* 寻路器。"""

    def __init__(self, game_map: GeneratedMap):
        self.map = game_map
        self.width = game_map.width
        self.height = game_map.height
        self.stair_links: dict[Point, Point] = {}
        for low, high in game_map.stair_links:
            self.stair_links[low] = high
            self.stair_links[high] = low
        self._weight_cache: dict[Point, float] = {}

    # ---------- 基础查询 ----------

    def walkable(self, cell: Point) -> bool:
        """石头和建筑占地不可走；水、金矿、草丛都可以走。"""
        return self.map.is_walkable(cell)

    def high(self, cell: Point) -> bool:
        return self.map.is_high(cell)

    def _cell(self, pos: tuple[float, float]) -> Point:
        return (math.floor(pos[0]), math.floor(pos[1]))

    @staticmethod
    def _center(cell: Point) -> tuple[float, float]:
        return (cell[0] + 0.5, cell[1] + 0.5)

    def _closest_walkable(self, cell: Point, max_radius: int = 12) -> Point | None:
        """起点/终点落在石头上时，找附近最近的可走格。"""
        if self.walkable(cell):
            return cell
        best: Point | None = None
        best_dist = math.inf
        for radius in range(1, max_radius + 1):
            for dx in range(-radius, radius + 1):
                for dy in range(-radius, radius + 1):
                    if max(abs(dx), abs(dy)) != radius:
                        continue
                    candidate = (cell[0] + dx, cell[1] + dy)
                    if not self.walkable(candidate):
                        continue
                    dist = dx * dx + dy * dy
                    if dist < best_dist:
                        best = candidate
                        best_dist = dist
            if best is not None:
                return best
        return None

    # ---------- 邻居与代价 ----------

    def _weight(self, cell: Point) -> float:
        """进入某个格子的代价倍率。"""
        cached = self._weight_cache.get(cell)
        if cached is not None:
            return cached
        near_obstacle = False
        for d in DIRS8:
            if not self.walkable((cell[0] + d[0], cell[1] + d[1])):
                near_obstacle = True
                break
        if not near_obstacle:
            # 高低台交界对地面单位来说也是“墙”，但楼梯口不算
            for d in DIRS4:
                n = (cell[0] + d[0], cell[1] + d[1])
                if not self.walkable(n):
                    continue
                if self.high(n) == self.high(cell):
                    continue
                if cell in self.map.stair_cells or n in self.map.stair_cells:
                    continue
                near_obstacle = True
                break

        weight = NEAR_OBSTACLE_WEIGHT if near_obstacle else 1.0
        if cell in self.map.water_cells:
            weight *= WATER_WEIGHT
        self._weight_cache[cell] = weight
        return weight

    def _neighbors(self, cell: Point) -> Iterator[tuple[Point, float]]:
        """产出 (邻居格, 基础移动距离)。"""
        level = self.high(cell)
        for d in DIRS8:
            n = (cell[0] + d[0], cell[1] + d[1])
            if not self.walkable(n):
                continue
            if self.high(n) != level:
                continue  # 普通相邻不能跨层，只能走楼梯
            if d[0] != 0 and d[1] != 0:
                # 对角线不允许从两个障碍之间擦过去
                side_a = (cell[0] + d[0], cell[1])
                side_b = (cell[0], cell[1] + d[1])
                if not self.walkable(side_a) or not self.walkable(side_b):
                    continue
                if self.high(side_a) != level or self.high(side_b) != level:
                    continue
                yield n, SQRT2
            else:
                yield n, 1.0

        # 楼梯：低处格子和高处格子直接相连
        linked = self.stair_links.get(cell)
        if linked is not None and self.walkable(linked):
            dist = math.hypot(linked[0] - cell[0], linked[1] - cell[1])
            yield linked, dist

    @staticmethod
    def _heuristic(a: Point, b: Point) -> float:
        """八角距离启发函数，1.0 的基础代价下是可采纳的。"""
        dx = abs(a[0] - b[0])
        dy = abs(a[1] - b[1])
        return max(dx, dy) + (SQRT2 - 1.0) * min(dx, dy)

    # ---------- A* 本体 ----------

    def _astar(
        self, start: Point, goal: Point, blocked: frozenset[Point]
    ) -> list[Point] | None:
        if not self.walkable(start) or not self.walkable(goal):
            return None
        if start in blocked or goal in blocked:
            return None

        open_heap: list[tuple[float, int, Point]] = []
        counter = 0
        heapq.heappush(open_heap, (self._heuristic(start, goal), counter, start))
        g_cost: dict[Point, float] = {start: 0.0}
        parent: dict[Point, Point] = {}
        closed: set[Point] = set()

        while open_heap:
            _, _, current = heapq.heappop(open_heap)
            if current in closed:
                continue
            if current == goal:
                path = [goal]
                while path[-1] != start:
                    path.append(parent[path[-1]])
                path.reverse()
                return path
            closed.add(current)

            for neighbor, step in self._neighbors(current):
                if neighbor in blocked:
                    continue
                new_cost = g_cost[current] + step * self._weight(neighbor)
                if new_cost >= g_cost.get(neighbor, math.inf):
                    continue
                g_cost[neighbor] = new_cost
                parent[neighbor] = current
                counter += 1
                heapq.heappush(
                    open_heap,
                    (new_cost + self._heuristic(neighbor, goal), counter, neighbor),
                )
        return None

    def _nearest_reachable_cell(
        self, start: Point, target: Point, blocked: frozenset[Point]
    ) -> Point | None:
        """目标不可达时，从起点所在连通块里找离 target 最近的格子。"""
        if not self.walkable(start):
            return None
        seen = {start}
        queue = deque([start])
        best: Point | None = start
        best_dist = math.inf
        while queue:
            cell = queue.popleft()
            dist = (cell[0] - target[0]) ** 2 + (cell[1] - target[1]) ** 2
            if dist < best_dist:
                best = cell
                best_dist = dist
            for neighbor, _ in self._neighbors(cell):
                if neighbor in blocked or neighbor in seen:
                    continue
                seen.add(neighbor)
                queue.append(neighbor)
        return best

    # ---------- 对外接口 ----------

    def find_path(
        self,
        start: tuple[float, float],
        goal: tuple[float, float],
        blockers: Iterable[tuple[float, float]] = (),
    ) -> list[tuple[float, float]]:
        """返回从 start 到 goal 的路点列表（格坐标，浮点数）。

        blockers 是其他单位的坐标：它们附近格子会临时禁走。
        如果加了阻挡后完全找不到路，会忽略阻挡再试一次。
        """
        start_cell = self._closest_walkable(self._cell(start))
        goal_cell = self._closest_walkable(self._cell(goal))
        if start_cell is None or goal_cell is None:
            return []

        blocked = frozenset(
            cell for cell in (self._cell(pos) for pos in blockers) if self.walkable(cell)
        )

        path = self._astar(start_cell, goal_cell, blocked)
        if path is None and blocked:
            # 友军可能把唯一通道堵死了；忽略它们再找一次
            path = self._astar(start_cell, goal_cell, frozenset())

        exact_goal = path is not None
        if path is None:
            # 目标所在连通块去不了：退到离目标最近的可达格
            nearest = self._nearest_reachable_cell(start_cell, goal_cell, frozenset())
            if nearest is None:
                return []
            if nearest == start_cell:
                path = [start_cell]
            else:
                path = self._astar(start_cell, nearest, frozenset())
            if path is None:
                return []

        points: list[tuple[float, float]] = [self._center(cell) for cell in path]

        # 起点和第一个路点在同一格时，去掉格心，避免单位先往回走
        if points and self._cell(start) == path[0]:
            points.pop(0)

        # 目标格可走时，用精确坐标替换最后一个格心
        if (
            exact_goal
            and path[-1] == goal_cell
            and self.walkable(goal_cell)
            and goal_cell not in blocked
        ):
            if not points:
                points.append(goal)
            else:
                points[-1] = (goal[0], goal[1])

        raw = [(start[0], start[1])] + points
        pulled = self._string_pull(raw)
        if pulled and math.dist(pulled[0], start) < 0.5:
            pulled.pop(0)
        return pulled

    def is_reachable(
        self,
        start: tuple[float, float],
        goal: tuple[float, float],
        blockers: Iterable[tuple[float, float]] = (),
    ) -> bool:
        return bool(self.find_path(start, goal, blockers))

    # ---------- 路径拉直 ----------

    def _string_pull(
        self, points: list[tuple[float, float]]
    ) -> list[tuple[float, float]]:
        """把格子折线拉直成尽量少的、可任意角度的线段。"""
        if len(points) <= 2:
            return points
        out: list[tuple[float, float]] = [points[0]]
        i = 0
        while i < len(points) - 1:
            j = len(points) - 1
            while j > i + 1:
                far = math.dist(points[i], points[j]) > MAX_PULL_DIST
                if not far and self._line_clear(points[i], points[j]):
                    break
                j -= 1
            out.append(points[j])
            i = j
        return out

    def _line_clear(
        self, a: tuple[float, float], b: tuple[float, float]
    ) -> bool:
        start_cell = self._cell(a)
        end_cell = self._cell(b)
        # 正好是一段楼梯时整段放行，单位沿对角线上下
        if self.stair_links.get(start_cell) == end_cell:
            return True
        # 相邻格的单步移动已经由 A* 邻居规则校验过（含对角落脚检查）
        if max(abs(start_cell[0] - end_cell[0]), abs(start_cell[1] - end_cell[1])) <= 1:
            return True

        dx = b[0] - a[0]
        dy = b[1] - a[1]
        dist = math.hypot(dx, dy)
        if dist <= 0.01:
            return True
        steps = max(1, math.ceil(dist / SAMPLE_STEP))

        # 第一遍只查中轴：会穿墙的候选线立刻淘汰
        prev = start_cell
        for i in range(1, steps + 1):
            t = i / steps
            p = (a[0] + dx * t, a[1] + dy * t)
            if not self.walkable(self._cell(p)):
                return False
            cell = self._cell(p)
            if cell != prev:
                if self.high(cell) != self.high(prev):
                    return False
                prev = cell

        # 第二遍沿垂直方向多点采样，保证整条线都不贴障碍
        length = dist
        perp = (-dy / length, dx / length)
        for i in range(1, steps + 1):
            t = i / steps
            p = (a[0] + dx * t, a[1] + dy * t)
            cell = self._cell(p)
            for side in (-1.0, 1.0):
                for reach in (0.1875, 0.375, PATH_CLEARANCE):
                    q = (p[0] + perp[0] * reach * side, p[1] + perp[1] * reach * side)
                    if not self.walkable(self._cell(q)):
                        return False
                    if self.high(self._cell(q)) != self.high(cell):
                        return False
        return True


def _cell_of(point: tuple[float, float]) -> Point:
    return (math.floor(point[0]), math.floor(point[1]))


def demo(seed: int | None = None, width: int = 60, height: int = 60) -> None:
    game_map = generate_map(width, height, seed)
    pathfinder = GridPathfinder(game_map)

    player = game_map.castles["player"]
    enemy = game_map.castles["enemy"]
    start = (player[0] + 0.5, player[1] + 2.5)
    goal = (enemy[0] + 0.5, enemy[1] + 2.5)

    path = pathfinder.find_path(start, goal)
    print(f"seed = {game_map.seed}")
    print(game_map.summary())
    print(f"玩家老家 -> 敌方老家：{len(path)} 个路点，{sum(map(lambda a, b: math.dist(a, b), path, path[1:])):.1f} 格")
    print(game_map.render({_cell_of(p) for p in path}))
    print("\n图例：P 玩家老家  E 敌方老家  T 中立塔  $ 金矿  * 石头  "
          "= 楼梯  ^ 高台  \" 草丛  ~ 水  + 路径")

    # 动态障碍：把路径中段附近的格子标成“友军”
    mid = path[len(path) // 2] if path else start
    blockers = [(mid[0] + 0.5, mid[1])] if path else []
    blocked_path = pathfinder.find_path(start, goal, blockers)
    print(f"加动态阻挡后仍能寻路：{len(blocked_path)} 个路点（忽略阻挡也能兜底）")

    # 校验：每一段楼梯的高处格都能从玩家老家走到
    unreachable = 0
    for _low, high in game_map.stair_links:
        if not pathfinder.is_reachable(start, (high[0] + 0.5, high[1] + 0.5)):
            unreachable += 1
    print(f"已有楼梯可达性：{len(game_map.stair_links) - unreachable}/{len(game_map.stair_links)} 条可达"
          "（部分小高台本来就没有楼梯，允许上不去）")
    if path:
        print("A* 演示完成。")


def main() -> None:
    parser = argparse.ArgumentParser(description="A* 网格寻路演示")
    parser.add_argument("--width", type=int, default=60, help="地图宽（格）")
    parser.add_argument("--height", type=int, default=60, help="地图高（格）")
    parser.add_argument("--seed", type=int, default=None, help="随机种子")
    args = parser.parse_args()
    demo(args.seed, args.width, args.height)


if __name__ == "__main__":
    main()
