"""Copy the Tiny Swords assets used by the game into the project asset folders.

The game only references files under graphics/; the raw pack is a build-time
source and may live outside the project. Run from anywhere:
    python tools/sync_tiny_swords.py

Source lookup order: $TINY_SWORDS_PACK, the in-project pack folder, then
../rts_tiny_swords_pack_backup next to the project.
"""

from pathlib import Path
import os
import shutil

ROOT = Path(__file__).resolve().parents[1]
PACK_CANDIDATES = [
    Path(os.environ["TINY_SWORDS_PACK"]) if os.environ.get("TINY_SWORDS_PACK") else None,
    ROOT / "Tiny Swords (Free Pack)",
    ROOT.parent / "rts_tiny_swords_pack_backup",
]

ASSETS = {
    "Units/Blue Units/Warrior/Warrior_Idle.png": "graphics/player/Warrior_Idle.png",
    "Units/Blue Units/Warrior/Warrior_Run.png": "graphics/player/Warrior_Run.png",
    "Units/Blue Units/Warrior/Warrior_Attack1.png": "graphics/player/Warrior_Attack1.png",
    "Units/Blue Units/Archer/Archer_Shoot.png": "graphics/player/Archer_Shoot.png",
    "Units/Blue Units/Archer/Arrow.png": "graphics/player/Arrow.png",
    "Buildings/Red Buildings/Tower.png": "graphics/buildings/EnemyTower.png",
    "Particle FX/Dust_01.png": "graphics/particles/Dust_01.png",
    "Particle FX/Water Splash.png": "graphics/particles/Water_Splash.png",
}


def find_pack() -> Path:
    for candidate in PACK_CANDIDATES:
        if candidate is not None and (candidate / "Units" / "Blue Units").is_dir():
            return candidate
    raise FileNotFoundError("Tiny Swords pack not found; set TINY_SWORDS_PACK")


def main() -> None:
    pack = find_pack()
    for source_name, dest_name in ASSETS.items():
        source = pack / source_name
        dest = ROOT / dest_name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, dest)
        print(f"copied {source} -> {dest.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
