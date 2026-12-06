"""模拟换电脑：只用 git 会提交的文件建干净副本，验证没装 Tiny Swords 也能运行。

用法:
    python tools/check_portability.py

流程:
1. 用 git ls-files（含未跟踪但可提交的文件）复制到临时目录；
2. 确认副本里没有 Tiny Swords (Free Pack)/ 和 .godot/；
3. Godot --headless --import 后运行主场景 240 帧；
4. 检查日志使用烘焙地图、没有脚本错误、没有引用资源包。
"""

from pathlib import Path
import shutil
import subprocess
import tempfile

from _godot import print_result, project_root, run_godot

BANNED = "Tiny Swords (Free Pack)"


def git_files(root: Path):
    output = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
        cwd=root,
    )
    return [p for p in output.decode("utf-8", "surrogateescape").split("\0") if p]


def main() -> int:
    root = project_root()
    if subprocess.run(["git", "rev-parse", "--is-inside-work-tree"], cwd=root,
                      capture_output=True).returncode != 0:
        print("FAIL: 项目不是 git 仓库")
        return 1

    tmp = Path(tempfile.mkdtemp(prefix="rts_portable_"))
    try:
        copied = 0
        for rel in git_files(root):
            src = root / rel
            if not src.is_file():
                continue
            dst = tmp / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            copied += 1

        print(f"干净副本: {tmp}（{copied} 个文件）")
        if (tmp / BANNED).exists():
            print("FAIL: 副本里出现了 Tiny Swords 资源包")
            return 1
        if (tmp / ".godot").exists():
            print("FAIL: 副本里出现了 .godot 缓存")
            return 1

        print("导入资源...")
        imported = run_godot(["--import"], tmp, timeout=600)
        print_result(imported)

        print("运行主场景...")
        result = run_godot(["--quit-after", "240"], tmp, timeout=300)
        log = (result.stdout or "") + (result.stderr or "")
        print_result(result)

        problems = []
        if "MapGenerator: 使用烘焙地图" not in log:
            problems.append("没有使用烘焙地图（地图可能仍依赖运行时生成）")
        for token in ("SCRIPT ERROR", "Parse Error", "Failed to load script"):
            if token in log:
                problems.append(f"日志包含 {token}")
        if BANNED in log:
            problems.append("运行日志引用了 Tiny Swords 资源包")

        if problems:
            print("FAIL:")
            for p in problems:
                print("  -", p)
            return 1
        print("PASS: 没有资源包也能导入并运行")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
