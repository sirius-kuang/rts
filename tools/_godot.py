"""Shared helpers for the project's Python tooling."""

from pathlib import Path
import os
import shutil
import subprocess


def project_root() -> Path:
    return Path(__file__).resolve().parents[1]


def find_godot() -> str:
    env = os.environ.get("GODOT_BIN")
    if env:
        return env
    for name in ("godot", "godot4", "godot.exe", "Godot.exe"):
        found = shutil.which(name)
        if found:
            return found
    home = Path.home()
    patterns = (
        "Desktop/Godot*.exe",
        "Downloads/Godot*.exe",
        "Desktop/Godot*/*.exe",
        "Downloads/Godot*/*.exe",
    )
    candidates = []
    for pattern in patterns:
        candidates.extend(home.glob(pattern))
    if candidates:
        return str(sorted(candidates)[-1])
    raise SystemExit(
        "找不到 Godot，请设置 GODOT_BIN 指向 Godot 可执行文件，例如：\n"
        '  GODOT_BIN="/path/to/Godot" python tools/bake_map.py'
    )


def run_godot(args, root: Path, timeout: int = 600) -> subprocess.CompletedProcess:
    cmd = [find_godot(), "--headless", "--path", str(root), *args]
    return subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
    )


def print_result(result: subprocess.CompletedProcess) -> None:
    if result.stdout:
        print(result.stdout, end="")
    if result.stderr:
        print(result.stderr, end="")
