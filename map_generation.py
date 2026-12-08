"""随机地图生成器（对应 Godot 项目里的 map_generator.gd）。

这里去掉了瓦片贴图、物理碰撞、烘焙等引擎细节，只保留算法本身：

1. 先放水域：城堡附近的安全区、随机生长的湖泊、一条连续弯曲的河；
2. 在空地上放矩形高台：第一座、面积不超过 16 的小高台、以及没命中
   ramp_chance 的大高台可以没有楼梯——有些高台本来就该上不去；
3. 清出双方城堡周围的空地，并保证两座城堡之间始终连通；
4. 依次放石头、金矿、草丛、中立塔楼，每放一类都检查不会堵死主路。

运行：
    python map_generation.py --seed 1
    python map_generation.py --width 80 --height 80 --seed 42
"""

from __future__ import annotations

import argparse
import math
import random
from dataclasses import dataclass, field
from typing import Iterable

Point = tuple[int, int]
DIRS4: tuple[Point, ...] = ((1, 0), (-1, 0), (0, 1), (0, -1))
DIRS8: tuple[Point, ...] = (
    (1, 0), (-1, 0), (0, 1), (0, -1),
    (1, 1), (1, -1), (-1, 1), (-1, -1),
)


@dataclass(frozen=True)
class Rect:
    """以格为单位的矩形，x/y 是左上角。"""

    x: int
    y: int
    w: int
    h: int

    @property
    def end_x(self) -> int:
        return self.x + self.w

    @property
    def end_y(self) -> int:
        return self.y + self.h

    def has(self, cell: Point) -> bool:
        return self.x <= cell[0] < self.end_x and self.y <= cell[1] < self.end_y

    def grown(self, n: int) -> "Rect":
        return Rect(self.x - n, self.y - n, self.w + 2 * n, self.h + 2 * n)

    def intersects(self, other: "Rect") -> bool:
        return not (
            self.end_x <= other.x or other.end_x <= self.x
            or self.end_y <= other.y or other.end_y <= self.y
        )

    def center(self) -> Point:
        return (self.x + self.w // 2, self.y + self.h // 2)

    def cells(self) -> Iterable[Point]:
        for y in range(self.y, self.end_y):
            for x in range(self.x, self.end_x):
                yield (x, y)


@dataclass
class GeneratedMap:
    """一张生成好的地图。寻路和 AI 都只依赖这个数据对象。"""

    width: int
    height: int
    seed: int
    plateaus: list[Rect] = field(default_factory=list)
    # 高台顶面（可走）与楼梯格
    plateau_cells: set[Point] = field(default_factory=set)
    stair_cells: set[Point] = field(default_factory=set)
    # 楼梯连接：每对是 (低处格, 高处格)，两格相邻
    stair_links: list[tuple[Point, Point]] = field(default_factory=list)
    # 静态障碍
    stone_cells: set[Point] = field(default_factory=set)
    tower_footprints: set[Point] = field(default_factory=set)
    # 装饰 / 资源
    water_cells: set[Point] = field(default_factory=set)
    mine_cells: set[Point] = field(default_factory=set)
    bush_cells: set[Point] = field(default_factory=set)
    # 建筑
    neutral_towers: list[Point] = field(default_factory=list)
    castles: dict[str, Point] = field(default_factory=dict)

    # ---------- 地形查询 ----------

    def inside(self, cell: Point) -> bool:
        return 0 <= cell[0] < self.width and 0 <= cell[1] < self.height

    def is_high(self, cell: Point) -> bool:
        return cell in self.plateau_cells

    def is_blocked(self, cell: Point) -> bool:
        """寻路意义上的静态障碍：石头和建筑占地。金矿和草丛不挡路。"""
        return cell in self.stone_cells or cell in self.tower_footprints

    def is_walkable(self, cell: Point) -> bool:
        return self.inside(cell) and not self.is_blocked(cell)

    def is_plain_ground(self, cell: Point) -> bool:
        """普通低地：不是高台、不是水面、不是障碍。"""
        return (
            self.inside(cell)
            and cell not in self.plateau_cells
            and cell not in self.water_cells
            and not self.is_blocked(cell)
        )

    def is_plateau_ground(self, cell: Point) -> bool:
        return cell in self.plateau_cells and not self.is_blocked(cell)

    # ---------- 渲染 ----------

    def render(self, path_cells: Iterable[Point] | None = None) -> str:
        """用字符画出一张地图，方便在终端里观察生成结果。"""
        overlay = set(path_cells or ())
        castles = {pos: name for name, pos in self.castles.items()}
        towers = set(self.neutral_towers)
        lines: list[str] = []
        for y in range(self.height):
            row: list[str] = []
            for x in range(self.width):
                cell = (x, y)
                if cell in overlay:
                    ch = "+"
                elif cell in castles:
                    ch = "P" if castles[cell] == "player" else "E"
                elif cell in towers:
                    ch = "T"
                elif cell in self.mine_cells:
                    ch = "$"
                elif cell in self.stone_cells:
                    ch = "*"
                elif cell in self.stair_cells:
                    ch = "="
                elif cell in self.plateau_cells:
                    ch = "^"
                elif cell in self.bush_cells:
                    ch = '"'
                elif cell in self.water_cells:
                    ch = "~"
                else:
                    ch = "."
                row.append(ch)
            lines.append("".join(row))
        return "\n".join(lines)

    def summary(self) -> dict[str, int]:
        return {
            "高台": len(self.plateaus),
            "楼梯": len(self.stair_links),
            "水域": len(self.water_cells),
            "石头": len(self.stone_cells),
            "金矿": len(self.mine_cells),
            "草丛": len(self.bush_cells),
            "中立塔": len(self.neutral_towers),
        }


class MapGenerator:
    # 和 Godot 版本保持一致的数量基准
    CASTLE_CLEAR_RADIUS = 4
    CASTLE_WATER_RADIUS = 6.0
    GOLD_COUNT = 9
    GOLD_MIN_SPACING = 6
    NEUTRAL_TOWER_COUNT = 3
    TARGET_LAKE_CELLS = (60, 180)
    RAMP_CHANCE = 0.8          # 大高台没有楼梯的概率是 20%

    def __init__(self, width: int = 60, height: int = 60, seed: int | None = None):
        self.width = width
        self.height = height
        self.seed = random.randrange(1, 2**31) if seed is None else seed
        self.rng = random.Random(self.seed)
        # 数量按 60x60 为基准缩放；河流按边长缩放，避免大地图变成胖水团
        self.area_scale = (width * height) / (60 * 60)
        self.linear_scale = math.sqrt(self.area_scale)

        self.plateaus: list[Rect] = []
        self.plateau_cells: set[Point] = set()
        self.stair_cells: set[Point] = set()
        self.stair_links: list[tuple[Point, Point]] = []
        self.stone_cells: set[Point] = set()
        self.water_cells: set[Point] = set()
        self.mine_cells: set[Point] = set()
        self.bush_cells: set[Point] = set()
        self.neutral_towers: list[Point] = []
        self.tower_footprints: set[Point] = set()
        self.castle_left: Point = (0, 0)
        self.castle_right: Point = (0, 0)
        self._castle_water_block: set[Point] = set()
        self._lake_groups: list[list[Point]] = []

    # ---------- 小工具 ----------

    def _scaled_count(self, n: int, at_least: int = 1) -> int:
        return max(at_least, round(n * self.area_scale))

    def _inside_interior(self, cell: Point) -> bool:
        return 1 <= cell[0] < self.width - 1 and 1 <= cell[1] < self.height - 1

    def _in_zones(self, cell: Point, zones: list[Rect]) -> bool:
        return any(zone.has(cell) for zone in zones)

    def _castle_zone(self, center: Point) -> Rect:
        return Rect(center[0] - 5, center[1] - 5, 11, 12)

    @staticmethod
    def _chebyshev(a: Point, b: Point) -> int:
        return max(abs(a[0] - b[0]), abs(a[1] - b[1]))

    def _stair_protected_cells(self) -> set[Point]:
        """楼梯入口附近不许放石头/矿/塔，避免把唯一通道堵死。"""
        protected: set[Point] = set()
        for low, high in self.stair_links:
            for cell in (low, high):
                for dx in range(-1, 2):
                    for dy in range(-1, 2):
                        protected.add((cell[0] + dx, cell[1] + dy))
        return protected

    # ---------- 主流程 ----------

    def generate(self) -> GeneratedMap:
        rng = self.rng
        mid_y = self.height // 2
        self.castle_left = (4, mid_y + rng.randint(-2, 2))
        self.castle_right = (self.width - 5, mid_y + rng.randint(-2, 2))

        self._place_water()
        self._place_plateaus()
        self._clear_castle_area(self.castle_left)
        self._clear_castle_area(self.castle_right)
        self._connect_castles()
        self._place_stones()
        self._place_gold_mines()
        self._place_bushes()
        self._place_neutral_towers()
        self._ensure_castles_connected()

        return GeneratedMap(
            width=self.width,
            height=self.height,
            seed=self.seed,
            plateaus=list(self.plateaus),
            plateau_cells=set(self.plateau_cells),
            stair_cells=set(self.stair_cells),
            stair_links=list(self.stair_links),
            stone_cells=set(self.stone_cells),
            tower_footprints=set(self.tower_footprints),
            water_cells=set(self.water_cells),
            mine_cells=set(self.mine_cells),
            bush_cells=set(self.bush_cells),
            neutral_towers=list(self.neutral_towers),
            castles={"player": self.castle_left, "enemy": self.castle_right},
        )

    # ---------- 水域 ----------

    def _build_castle_water_block(self) -> set[Point]:
        """城堡周围不允许进水，但把圆形边界做成轻微起伏。"""
        block: set[Point] = set()
        for center in (self.castle_left, self.castle_right):
            phase = self.rng.uniform(0.0, math.tau)
            cx, cy = center
            for dy in range(-10, 11):
                for dx in range(-10, 11):
                    dist = math.hypot(dx, dy)
                    if dist > 10.0:
                        continue
                    angle = math.atan2(dy, dx)
                    wobble = (
                        0.75 * math.sin(angle * 3.0 + phase)
                        + 0.50 * math.sin(angle * 7.0 + phase * 1.7)
                        + 0.30 * math.sin(angle * 11.0 + phase * 0.6)
                    )
                    limit = self.CASTLE_WATER_RADIUS + 1.2 + wobble
                    if dist <= self.CASTLE_WATER_RADIUS or dist <= limit:
                        block.add((cx + dx, cy + dy))
        return block

    def _water_can_be(self, cell: Point, zones: list[Rect]) -> bool:
        if not (0 <= cell[0] < self.width and 0 <= cell[1] < self.height):
            return False
        if cell in self.plateau_cells or cell in self.stair_cells:
            return False
        if cell in self.water_cells or cell in self._castle_water_block:
            return False
        if self._in_zones(cell, zones):
            return False
        return True

    def _grow_lake(self, zones: list[Rect]) -> None:
        """随机从种子格向四周生长，得到不规则的湖面。"""
        for _ in range(80):
            seed = (
                self.rng.randint(1, self.width - 2),
                self.rng.randint(1, self.height - 2),
            )
            if not self._water_can_be(seed, zones):
                continue
            target = self.rng.randint(*self.TARGET_LAKE_CELLS)
            cells = {seed}
            frontier = [(seed[0] + d[0], seed[1] + d[1]) for d in DIRS4]
            guard = 0
            while len(cells) < target and frontier and guard < target * 50:
                guard += 1
                idx = self.rng.randrange(len(frontier))
                cell = frontier.pop(idx)
                if cell in cells or not self._water_can_be(cell, zones):
                    continue
                cells.add(cell)
                for d in DIRS4:
                    n = (cell[0] + d[0], cell[1] + d[1])
                    if n not in cells:
                        frontier.append(n)
            # 太小的湖不要，避免地图上出现零散水点
            if len(cells) >= min(100, target):
                self.water_cells |= cells
                self._lake_groups.append(list(cells))
                return

    def _place_river(self) -> None:
        """用多层正弦叠出一条连续弯曲的河，从地图上边流到下边。

        Godot 版本会尝试折线、DFS、变宽等多种候选；这里保留最核心的
        “多频正弦 + 端点收拢 + 可变河宽”，形状要求（不能长直线）一致。
        """
        rng = self.rng
        zones = [self._castle_zone(self.castle_left), self._castle_zone(self.castle_right)]
        mid = self.width / 2.0
        # 有湖时让河尽量穿过湖心，水域自然融合
        if self._lake_groups:
            lake = min(
                self._lake_groups,
                key=lambda cells: abs(sum(c[0] for c in cells) / len(cells) - mid),
            )
            center = sum(c[0] for c in lake) / len(lake)
            center = min(max(center, self.width * 0.30), self.width * 0.70)
        else:
            center = mid + rng.uniform(-self.width * 0.06, self.width * 0.06)

        amp1 = self.width * rng.uniform(0.06, 0.10)
        amp2 = self.width * rng.uniform(0.03, 0.05)
        freq1 = rng.uniform(0.10, 0.16)
        freq2 = rng.uniform(0.23, 0.32)
        phase1 = rng.uniform(0.0, math.tau)
        phase2 = rng.uniform(0.0, math.tau)
        phase3 = rng.uniform(0.0, math.tau)

        for y in range(-2, self.height + 2):
            t = min(max(y / max(1, self.height - 1), 0.0), 1.0)
            taper = math.sqrt(math.sin(math.pi * t))  # 两端收拢到同一个入口
            offset = (
                amp1 * math.sin(y * freq1 + phase1)
                + amp2 * math.sin(y * freq2 + phase2)
            ) * taper
            x_center = center + offset
            half = 1.1 + 1.0 * math.sin(y * 0.09 + phase3)  # 河宽 2~4 格
            half = min(max(half, 0.9), 2.1)
            for dx in range(-2, 3):
                if abs(dx) > half:
                    continue
                cell = (round(x_center) + dx, y)
                if not (0 <= cell[0] < self.width and 0 <= cell[1] < self.height):
                    continue
                if self._in_zones(cell, zones) or cell in self._castle_water_block:
                    continue
                self.water_cells.add(cell)

    def _place_water(self) -> None:
        zones = [self._castle_zone(self.castle_left), self._castle_zone(self.castle_right)]
        self._castle_water_block = self._build_castle_water_block()
        lake_count = max(1, round(self.rng.randint(1, 3) * self.linear_scale))
        for _ in range(lake_count):
            self._grow_lake(zones)
        self._place_river()

    # ---------- 高台与楼梯 ----------

    def _make_top_shape(self, top: Rect) -> set[Point]:
        shape = set(top.cells())
        # 大一点的高台随机削掉四角，避免全是死板矩形
        if top.w >= 4 and top.h >= 4:
            corners = [
                (top.x, top.y), (top.end_x - 1, top.y),
                (top.x, top.end_y - 1), (top.end_x - 1, top.end_y - 1),
            ]
            for corner in corners:
                if self.rng.random() < 0.65:
                    shape.discard(corner)
                    if self.rng.random() < 0.35:
                        # 沿一条边多削一格，形成斜角
                        cx, cy = corner
                        extra = (cx + (1 if cx == top.x else -1), cy) if self.rng.random() < 0.5 \
                            else (cx, cy + (1 if cy == top.y else -1))
                        shape.discard(extra)
        return shape

    def _is_low_plain(self, cell: Point) -> bool:
        return (
            self._inside_interior(cell)
            and cell not in self.plateau_cells
            and cell not in self.water_cells
            and cell not in self.stone_cells
        )

    def _choose_stairs(self, shape: set[Point]) -> tuple[set[Point], list[tuple[Point, Point]]]:
        """在左右边缘找可以接楼梯的格子；可能一个合适的位置都没有。"""
        options: dict[str, list[Point]] = {"left": [], "right": []}
        for cell in shape:
            x, y = cell
            if (x - 1, y) not in shape and self._is_low_plain((x - 1, y)):
                options["left"].append(cell)
            if (x + 1, y) not in shape and self._is_low_plain((x + 1, y)):
                options["right"].append(cell)
        for side in options:
            self.rng.shuffle(options[side])

        want = 1 if len(shape) < 40 else 2
        chosen: list[Point] = []
        links: list[tuple[Point, Point]] = []
        for side in self.rng.sample(["left", "right"], 2):
            for cell in options[side]:
                if cell in self.stair_cells:
                    continue
                if any(self._chebyshev(cell, other) < 3 for other in chosen):
                    continue
                outside = (cell[0] - 1, cell[1]) if side == "left" else (cell[0] + 1, cell[1])
                chosen.append(cell)
                links.append((outside, cell))
                if len(chosen) >= want:
                    return set(chosen), links
        return set(chosen), links

    def _plateau_footprint(self, top: Rect) -> Rect:
        # 顶部 + 左右各留一列给楼梯 + 南面一行岩壁
        return Rect(top.x - 1, top.y, top.w + 2, top.h + 2)

    def _rect_touches_water(self, rect: Rect) -> bool:
        return any(cell in self.water_cells for cell in rect.cells())

    def _place_plateaus(self) -> None:
        rng = self.rng
        tiny = max(1, round(rng.randint(1, 3) * 0.5 * self.area_scale))
        elongated = max(1, round(rng.randint(1, 3) * 0.5 * self.area_scale))
        normal = max(1, round(rng.randint(5, 10) * 0.5 * self.area_scale))
        plans = ["normal"] * normal + ["tiny"] * tiny + ["elongated"] * elongated
        rng.shuffle(plans)

        zones = [self._castle_zone(self.castle_left), self._castle_zone(self.castle_right)]
        attempts = 0
        while len(self.plateaus) < len(plans) and attempts < 20000:
            attempts += 1
            kind = plans[len(self.plateaus)]
            if kind == "tiny":
                w, h = rng.randint(1, 4), rng.randint(1, 4)
            elif kind == "elongated":
                if rng.random() < 0.5:
                    w, h = rng.randint(8, 16), rng.randint(2, 6)
                else:
                    w, h = rng.randint(2, 6), rng.randint(8, 16)
            else:
                w = rng.randint(10, 20)
                h = rng.randint(8, 12)

            px = rng.randint(1, max(1, self.width - w - 1))
            py = rng.randint(1, max(1, self.height - h - 2))
            top = Rect(px, py, w, h)
            footprint = self._plateau_footprint(top)

            if footprint.grown(1).intersects(zones[0]) or footprint.grown(1).intersects(zones[1]):
                continue
            if self._rect_touches_water(footprint):
                continue
            if any(self._plateau_footprint(other).intersects(footprint) for other in self.plateaus):
                continue

            shape = self._make_top_shape(top)
            stair_cells: set[Point] = set()
            links: list[tuple[Point, Point]] = []
            # 和 Godot 版一致：第一座高台、面积不超过 16 的小高台不放楼梯，
            # 大高台也只有 ramp_chance 的概率尝试；没有楼梯就保持不可达。
            is_first = not self.plateaus
            want_ramp = (
                not is_first
                and len(shape) > 16
                and self.rng.random() < self.RAMP_CHANCE
            )
            if want_ramp:
                stair_cells, links = self._choose_stairs(shape)

            self.plateaus.append(top)
            self.plateau_cells |= shape
            self.stair_cells |= stair_cells
            self.stair_links.extend(links)

    # ---------- 城墙与连通性 ----------

    def _is_nav_walkable(self, cell: Point, extra_blocked: frozenset[Point]) -> bool:
        return (
            0 <= cell[0] < self.width
            and 0 <= cell[1] < self.height
            and cell not in self.stone_cells
            and cell not in self.tower_footprints
            and cell not in extra_blocked
        )

    def _stair_map(self) -> dict[Point, Point]:
        links: dict[Point, Point] = {}
        for low, high in self.stair_links:
            links[low] = high
            links[high] = low
        return links

    def _reachable(self, start: Point, extra_blocked: frozenset[Point] = frozenset()) -> set[Point]:
        """按“同层可走、楼梯连通高低层”的规则做 BFS。"""
        if not self._is_nav_walkable(start, extra_blocked):
            return set()
        links = self._stair_map()
        seen = {start}
        queue = [start]
        head = 0
        while head < len(queue):
            cell = queue[head]
            head += 1
            level = cell in self.plateau_cells
            for d in DIRS4:
                n = (cell[0] + d[0], cell[1] + d[1])
                if n in seen or not self._is_nav_walkable(n, extra_blocked):
                    continue
                if (n in self.plateau_cells) == level:
                    seen.add(n)
                    queue.append(n)
            linked = links.get(cell)
            if linked is not None and linked not in seen \
                    and self._is_nav_walkable(linked, extra_blocked):
                seen.add(linked)
                queue.append(linked)
        return seen

    def _route_connected(
        self, a: Point, b: Point, extra_blocked: frozenset[Point] = frozenset()
    ) -> bool:
        return b in self._reachable(a, extra_blocked)

    def _clear_castle_area(self, center: Point) -> None:
        """城堡周围清出一块空地，并保证下方有出兵走廊。"""
        cx, cy = center
        for y in range(cy - self.CASTLE_CLEAR_RADIUS, cy + self.CASTLE_CLEAR_RADIUS + 1):
            for x in range(cx - self.CASTLE_CLEAR_RADIUS, cx + self.CASTLE_CLEAR_RADIUS + 1):
                cell = (x, y)
                if not self._inside_interior(cell):
                    continue
                if (x - cx) ** 2 + (y - cy) ** 2 <= self.CASTLE_CLEAR_RADIUS ** 2:
                    self._open_cell(cell)
        for dy in range(0, 7):
            for dx in range(-2, 3):
                cell = (cx + dx, cy + dy)
                if self._inside_interior(cell):
                    self._open_cell(cell)

    def _open_cell(self, cell: Point) -> None:
        self.water_cells.discard(cell)
        self.stone_cells.discard(cell)

    def _carve_corridor(self, a: Point, b: Point) -> None:
        """兜底：沿 A→B 强行清出一条 3 格宽的走廊。"""
        steps = max(abs(b[0] - a[0]), abs(b[1] - a[1]))
        for i in range(steps + 1):
            t = i / max(steps, 1)
            px = round(a[0] + (b[0] - a[0]) * t)
            py = round(a[1] + (b[1] - a[1]) * t)
            for dx in range(-1, 2):
                for dy in range(-1, 2):
                    cell = (px + dx, py + dy)
                    self.plateau_cells.discard(cell)
                    self.stair_cells.discard(cell)
                    self.water_cells.discard(cell)
                    self.stone_cells.discard(cell)
        self.stair_links = [
            (low, high) for low, high in self.stair_links
            if high in self.plateau_cells
        ]

    def _connect_castles(self) -> None:
        start = (self.castle_left[0], self.castle_left[1] + 2)
        goal = (self.castle_right[0], self.castle_right[1] + 2)
        if not self._route_connected(start, goal):
            self._carve_corridor(start, goal)

    def _ensure_castles_connected(self) -> None:
        """万一是石头/塔楼把主路堵死，逐个移除直到重新连通。"""
        start = (self.castle_left[0], self.castle_left[1] + 2)
        goal = (self.castle_right[0], self.castle_right[1] + 2)
        guard = 0
        while not self._route_connected(start, goal) and guard < 500:
            guard += 1
            if self.stone_cells:
                self.stone_cells.pop()
            elif self.neutral_towers:
                tower = self.neutral_towers.pop()
                for dx in range(-1, 2):
                    for dy in range(-2, 3):
                        self.tower_footprints.discard((tower[0] + dx, tower[1] + dy))
            else:
                break

    # ---------- 石头 ----------

    def _can_place_rock(self, cell: Point, zones: list[Rect], protected: set[Point]) -> bool:
        if cell in self.stair_cells or cell in protected or cell in self.stone_cells:
            return False
        if cell in self.water_cells or cell in self.mine_cells:
            return False
        if self._in_zones(cell, zones):
            return False
        # 岸边一格留空，单位上下水不会被石头卡住
        for dx in range(-1, 2):
            for dy in range(-1, 2):
                if (cell[0] + dx, cell[1] + dy) in self.water_cells:
                    return False
        return cell in self.plateau_cells or self._is_low_plain(cell)

    def _place_stones(self) -> None:
        rng = self.rng
        zones = [self._castle_zone(self.castle_left), self._castle_zone(self.castle_right)]
        protected = self._stair_protected_cells()
        target = self._scaled_count(rng.randint(18, 28))
        guard = 0
        while len(self.stone_cells) < target and guard < self._scaled_count(200):
            guard += 1
            center = None
            for _ in range(120):
                cell = (rng.randint(3, self.width - 4), rng.randint(3, self.height - 4))
                if not self._can_place_rock(cell, zones, protected):
                    continue
                if any(self._chebyshev(cell, other) < 5 for other in self.stone_cells):
                    continue
                center = cell
                break
            if center is None:
                break

            on_plateau = center in self.plateau_cells
            roll = rng.random()
            group_size = 1 if roll < 0.10 else (3 if roll >= 0.60 else 2)
            group = [center]
            for _ in range(20):
                if len(group) >= group_size:
                    break
                off = rng.choice(DIRS8)
                cell = (center[0] + off[0], center[1] + off[1])
                if cell in group or cell in self.stone_cells:
                    continue
                if not self._can_place_rock(cell, zones, protected):
                    continue
                if (cell in self.plateau_cells) != on_plateau:
                    continue
                group.append(cell)
            self.stone_cells.update(group)

        # 石头不能把两座城堡隔断
        start = (self.castle_left[0], self.castle_left[1] + 2)
        goal = (self.castle_right[0], self.castle_right[1] + 2)
        guard = 0
        while not self._route_connected(start, goal) and self.stone_cells and guard < 200:
            guard += 1
            self.stone_cells.pop()

    # ---------- 金矿 ----------

    def _gold_terrain_ok(self, cell: Point) -> bool:
        on_plateau = cell in self.plateau_cells
        if not on_plateau and not self._is_low_plain(cell):
            return False
        for dx in range(-1, 2):
            for dy in range(-1, 2):
                n = (cell[0] + dx, cell[1] + dy)
                if not self._inside_interior(n):
                    return False
                if on_plateau:
                    if n not in self.plateau_cells:
                        return False
                elif not self._is_low_plain(n):
                    return False
                if n in self.stone_cells:
                    return False
        return True

    def _gold_spot_ok(self, cell: Point, zones: list[Rect], protected: set[Point]) -> bool:
        if cell in self.stair_cells or cell in protected or self._in_zones(cell, zones):
            return False
        if cell in self.stone_cells or cell in self.mine_cells:
            return False
        if cell not in self.plateau_cells and not self._is_low_plain(cell):
            return False
        if not self._gold_terrain_ok(cell):
            return False
        return all(
            self._chebyshev(cell, other) >= self.GOLD_MIN_SPACING
            for other in self.mine_cells
        )

    def _find_gold_center(
        self, zones: list[Rect], protected: set[Point], x_min: int, x_max: int
    ) -> Point | None:
        for _ in range(120):
            cell = (
                self.rng.randint(x_min, x_max),
                self.rng.randint(3, self.height - 4),
            )
            if self._gold_spot_ok(cell, zones, protected):
                return cell
        return None

    def _place_gold_mines(self) -> None:
        rng = self.rng
        zones = [self._castle_zone(self.castle_left), self._castle_zone(self.castle_right)]
        protected = self._stair_protected_cells()
        total = self._scaled_count(self.GOLD_COUNT)
        pair_count = max(1, total // 2)
        mid_x = self.width // 2
        max_offset = max(8, round(24.0 * self.linear_scale))
        band_height = max(2.0, (self.height - 12) / pair_count)

        for pair_index in range(pair_count):
            y_min = 6 + int(round(band_height * pair_index))
            y_max = min(6 + int(round(band_height * (pair_index + 1))) - 1, self.height - 7)
            for _ in range(60):
                left_cell = (
                    self.castle_left[0] + rng.randint(7, max_offset),
                    rng.randint(y_min, max(y_min, y_max)),
                )
                right_cell = (
                    self.castle_right[0] - rng.randint(7, max_offset),
                    rng.randint(y_min, max(y_min, y_max)),
                )
                if left_cell[0] >= mid_x - 1 or right_cell[0] <= mid_x:
                    continue
                if not self._gold_spot_ok(left_cell, zones, protected):
                    continue
                if not self._gold_spot_ok(right_cell, zones, protected):
                    continue
                self.mine_cells.add(left_cell)
                self.mine_cells.add(right_cell)
                break
            else:
                # 地形实在放不下时，在左右半图各补一个
                fallback_left = self._find_gold_center(zones, protected, 3, mid_x - 2)
                fallback_right = self._find_gold_center(
                    zones, protected, mid_x + 1, self.width - 4
                )
                if fallback_left is not None:
                    self.mine_cells.add(fallback_left)
                if fallback_right is not None:
                    self.mine_cells.add(fallback_right)

        # 奇数总量时在玩家半场多一座，玩家 5 : AI 4，略微利好玩家
        if total % 2 == 1:
            bonus = self._find_gold_center(zones, protected, 3, mid_x - 2)
            if bonus is not None:
                self.mine_cells.add(bonus)

        self._prune_unreachable_mines()
        self._top_up_mines(zones, protected, total)

    def _mine_reachable(self, mine: Point, reachable: set[Point]) -> bool:
        # 金矿本身不挡路，矿工站在相邻格挖矿
        return any(
            (mine[0] + dx, mine[1] + dy) in reachable
            for dx in (-1, 0, 1) for dy in (-1, 0, 1)
            if dx or dy
        )

    def _prune_unreachable_mines(self) -> None:
        start = (self.castle_left[0], self.castle_left[1] + 2)
        reachable = self._reachable(start)
        unreachable = [mine for mine in self.mine_cells if not self._mine_reachable(mine, reachable)]
        for mine in unreachable:
            self.mine_cells.discard(mine)

    def _top_up_mines(self, zones: list[Rect], protected: set[Point], total: int) -> None:
        """去掉不可达矿后数量不足时，随机补到目标数量。"""
        rng = self.rng
        attempts = 0
        while len(self.mine_cells) < total and attempts < 600:
            attempts += 1
            cell = (rng.randint(3, self.width - 4), rng.randint(3, self.height - 4))
            if not self._gold_spot_ok(cell, zones, protected):
                continue
            start = (self.castle_left[0], self.castle_left[1] + 2)
            if not self._mine_reachable(cell, self._reachable(start)):
                continue
            self.mine_cells.add(cell)

    # ---------- 草丛 ----------

    def _can_place_bush(self, x: int, y: int, zones: list[Rect], protected: set[Point]) -> bool:
        for dx in (0, 1):
            for dy in (0, 1):
                cell = (x + dx, y + dy)
                if not self._is_low_plain(cell) or cell in self.stair_cells:
                    return False
                if cell in self.stone_cells or cell in self.mine_cells or cell in protected:
                    return False
                if self._in_zones(cell, zones):
                    return False
        return True

    def _add_bush_patch(
        self, center: Point, rx: float, ry: float, theta: float,
        zones: list[Rect], protected: set[Point],
    ) -> None:
        cos_t, sin_t = math.cos(theta), math.sin(theta)
        for dx in range(-math.ceil(rx), math.ceil(rx) + 1):
            for dy in range(-math.ceil(ry), math.ceil(ry) + 1):
                # 旋转椭圆
                lx = dx * cos_t + dy * sin_t
                ly = -dx * sin_t + dy * cos_t
                if (lx / rx) ** 2 + (ly / ry) ** 2 > 1.0:
                    continue
                x = center[0] + dx
                y = center[1] + dy
                if not self._inside_interior((x, y)):
                    continue
                if not self._can_place_bush(x, y, zones, protected):
                    continue
                self.bush_cells.add((x, y))

    def _place_bushes(self) -> None:
        rng = self.rng
        zones = [self._castle_zone(self.castle_left), self._castle_zone(self.castle_right)]
        protected = self._stair_protected_cells()
        patch_count = self._scaled_count(rng.randint(4, 6) * 2)
        for _ in range(patch_count):
            center = None
            for _ in range(80):
                cell = (rng.randint(3, self.width - 5), rng.randint(3, self.height - 5))
                if self._can_place_bush(cell[0], cell[1], zones, protected):
                    center = cell
                    break
            if center is None:
                continue
            self._add_bush_patch(
                center,
                rng.uniform(2.0, 3.4),
                rng.uniform(1.7, 2.9),
                rng.uniform(0.0, math.tau),
                zones,
                protected,
            )

        # 两座高台之间再补一条弯曲草带，像天然的分界线
        if len(self.plateaus) >= 2:
            a = rng.choice(self.plateaus).center()
            b = rng.choice(self.plateaus).center()
            perp = (-(b[1] - a[1]), b[0] - a[0])
            length = max(1.0, math.hypot(perp[0], perp[1]))
            px, py = perp[0] / length, perp[1] / length
            for i in range(7):
                t = i / 6.0
                wave = math.sin(t * math.pi * 2.0) * 2.5
                cx = round(a[0] + (b[0] - a[0]) * t + px * wave)
                cy = round(a[1] + (b[1] - a[1]) * t + py * wave)
                self._add_bush_patch((cx, cy), 1.8, 1.2, math.atan2(b[1] - a[1], b[0] - a[0]),
                                     zones, protected)

    # ---------- 中立塔楼 ----------

    def _tower_footprint_cells(self, cell: Point) -> set[Point]:
        return {
            (cell[0] + dx, cell[1] + dy)
            for dx in range(-1, 2) for dy in range(-2, 3)
        }

    def _can_place_tower(
        self, cell: Point, zones: list[Rect], protected: set[Point]
    ) -> bool:
        # 建筑周围 2~3 格内不能有矿、楼梯和保护格
        for dx in range(-2, 3):
            for dy in range(-3, 4):
                n = (cell[0] + dx, cell[1] + dy)
                if n in self.mine_cells or n in self.stair_cells or n in protected:
                    return False
        for dx in range(-1, 2):
            for dy in range(-2, 2):
                n = (cell[0] + dx, cell[1] + dy)
                if not self._is_low_plain(n):
                    return False
                if n in self.stone_cells or n in self.water_cells or n in self.bush_cells:
                    return False
                if self._in_zones(n, zones):
                    return False
        # 入口在塔心下方约 2~4 格，必须留出干净平地
        for dx in range(-1, 2):
            for dy in range(2, 5):
                n = (cell[0] + dx, cell[1] + dy)
                if n in self.stair_cells or not self._is_low_plain(n):
                    return False
                if n in self.stone_cells or n in self.water_cells or n in self.bush_cells:
                    return False
                if self._in_zones(n, zones):
                    return False
        if any(self._chebyshev(cell, other) < 10 for other in self.neutral_towers):
            return False
        footprint = frozenset(self._tower_footprint_cells(cell))
        start = (self.castle_left[0], self.castle_left[1] + 2)
        goal = (self.castle_right[0], self.castle_right[1] + 2)
        return self._route_connected(start, goal, footprint)

    def _place_neutral_towers(self) -> None:
        rng = self.rng
        count = self._scaled_count(self.NEUTRAL_TOWER_COUNT, at_least=0)
        if count <= 0:
            return
        zones = [self._castle_zone(self.castle_left), self._castle_zone(self.castle_right)]
        protected = self._stair_protected_cells()
        mid_x = self.width // 2
        spread = max(1, round(16.0 * self.linear_scale))
        for i in range(count):
            y_min = 7 + int((self.height - 14) * i / count)
            y_max = 7 + int((self.height - 14) * (i + 1) / count) - 1
            y_max = max(y_max, y_min)
            cell = None
            for _ in range(120):
                candidate = (
                    rng.randint(mid_x - spread, mid_x + spread),
                    rng.randint(y_min, min(y_max, self.height - 8)),
                )
                if self._can_place_tower(candidate, zones, protected):
                    cell = candidate
                    break
            if cell is None:
                for _ in range(800):
                    candidate = (rng.randint(8, self.width - 9), rng.randint(7, self.height - 8))
                    if self._can_place_tower(candidate, zones, protected):
                        cell = candidate
                        break
            if cell is None:
                continue
            self.neutral_towers.append(cell)
            self.tower_footprints |= self._tower_footprint_cells(cell)

def generate_map(width: int = 60, height: int = 60, seed: int | None = None) -> GeneratedMap:
    return MapGenerator(width, height, seed).generate()


def main() -> None:
    parser = argparse.ArgumentParser(description="随机 RTS 地图生成器")
    parser.add_argument("--width", type=int, default=60, help="地图宽（格）")
    parser.add_argument("--height", type=int, default=60, help="地图高（格）")
    parser.add_argument("--seed", type=int, default=None, help="随机种子（相同种子生成相同地图）")
    args = parser.parse_args()

    game_map = generate_map(args.width, args.height, args.seed)
    print(f"seed = {game_map.seed}")
    print(game_map.summary())
    print(game_map.render())
    print("\n图例：P 玩家老家  E 敌方老家  T 中立塔  $ 金矿  * 石头  "
          "= 楼梯  ^ 高台  \" 草丛  ~ 水")


if __name__ == "__main__":
    main()
