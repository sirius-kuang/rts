"""把 map.tscn 的程序生成结果烘焙成场景里的 TileMapLayer 瓦片。

用法:
    python tools/bake_map.py
    python tools/bake_map.py --seed 12345
    python tools/bake_map.py --seed 0        # 每次随机，烘焙结果不可复现

省略 --seed 时使用 tools/bake_map.gd 里的 BAKE_SEED。
第一次烘焙会先导出楼梯蒙版 PNG，脚本会自动导入资源后再烘焙第二遍。
"""

from pathlib import Path
import argparse

from _godot import print_result, project_root, run_godot

ROOT = project_root()
MASK_PNG = ROOT / "graphics" / "Tileset" / "tilemap_stair_mask.png"


def bake(extra_args):
    scene_args = ["res://tools/bake_map.tscn", *extra_args]
    result = run_godot(scene_args, ROOT)
    print_result(result)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="烘焙 res://map.tscn")
    parser.add_argument(
        "--seed",
        type=int,
        default=None,
        help="地图随机种子；省略则用 bake_map.gd 的 BAKE_SEED；0 = 随机",
    )
    args = parser.parse_args()
    extra = []
    if args.seed is not None:
        extra = ["--", f"--seed={args.seed}"]

    mask_existed = MASK_PNG.exists()
    result = bake(extra)
    if "BakeMap: 完成" in result.stdout:
        print("烘焙完成：map.tscn / graphics/Tileset/map_tileset.tres / map_nav.json")
        return 0

    if "已导出" in result.stdout and not mask_existed:
        print("楼梯蒙版已导出，导入资源后重跑烘焙...")
        imported = run_godot(["--import"], ROOT)
        print_result(imported)
        result = bake(extra)
        if "BakeMap: 完成" in result.stdout:
            print("烘焙完成：map.tscn / graphics/Tileset/map_tileset.tres / map_nav.json")
            return 0

    if "SCRIPT ERROR" in result.stdout or "Parse Error" in result.stdout:
        print("烘焙失败：脚本报错，请检查上面的日志")
    else:
        print("烘焙失败：请检查上面的日志")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
