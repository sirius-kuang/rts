"""生成像素风结算横幅：金色 VICTORY、灰色 DEFEAT。

用法（项目目录下）：
    python tools/gen_end_banners.py

纯标准库实现，不依赖 Pillow。字体是手写 5x7 像素点阵，
按整数倍放大，保证边缘是硬像素、没有抗锯齿。
"""

from pathlib import Path
import struct
import zlib

# 5x7 大写点阵（1 = 实心像素）
FONT = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01111"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
    "J": ["00111", "00010", "00010", "00010", "00010", "10010", "01100"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
}

GLYPH_W = 5
GLYPH_H = 7
LETTER_GAP = 1
SCALE = 12
PADDING = 3
SHADOW_OFFSET = 1

GOLD = {
    "outline": (43, 24, 2, 255),
    "shadow": (0, 0, 0, 120),
    "bands": [
        (255, 240, 160), (255, 217, 91), (255, 193, 48), (242, 165, 26),
        (222, 139, 16), (196, 113, 10), (168, 91, 7),
    ],
    "top": (255, 251, 224),
    "bottom": (122, 62, 4),
    "left": 1.10,
    "right": 0.82,
}

GRAY = {
    "outline": (22, 25, 29, 255),
    "shadow": (0, 0, 0, 120),
    "bands": [
        (242, 244, 245), (221, 225, 228), (198, 203, 207), (174, 180, 185),
        (150, 157, 163), (126, 134, 141), (102, 110, 117),
    ],
    "top": (255, 255, 255),
    "bottom": (70, 78, 85),
    "left": 1.08,
    "right": 0.84,
}


def scale_color(c, factor):
    return tuple(max(0, min(255, round(v * factor))) for v in c) + (255,)


def text_mask(text):
    """返回 (宽, 高, set[(x, y)])，坐标相对点阵文字左上角。"""
    width = 0
    for i, ch in enumerate(text):
        width += GLYPH_W
        if i != len(text) - 1:
            width += LETTER_GAP
    mask = set()
    pen_x = 0
    for ch in text:
        rows = FONT[ch]
        for y, row in enumerate(rows):
            for x, bit in enumerate(row):
                if bit == "1":
                    mask.add((pen_x + x, y))
        pen_x += GLYPH_W + LETTER_GAP
    return width, GLYPH_H, mask


def render(text, palette):
    text_w, text_h, mask = text_mask(text)
    logical_w = text_w + PADDING * 2 + 1 + SHADOW_OFFSET
    logical_h = text_h + PADDING * 2 + 1 + SHADOW_OFFSET
    origin_x = PADDING
    origin_y = PADDING

    # 1) 剪影（文字 + 1px 外描边），用于画阴影
    silhouette = set()
    for (x, y) in mask:
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                silhouette.add((x + dx, y + dy))

    pixels = [[(0, 0, 0, 0)] * logical_w for _ in range(logical_h)]

    def put(px, py, color):
        if 0 <= px < logical_w and 0 <= py < logical_h:
            pixels[py][px] = color

    # 2) 投影：整体向右下偏移
    for (x, y) in silhouette:
        put(origin_x + x + SHADOW_OFFSET, origin_y + y + SHADOW_OFFSET,
            palette["shadow"])

    # 3) 描边
    for (x, y) in silhouette:
        if (x, y) not in mask:
            put(origin_x + x, origin_y + y, palette["outline"])

    # 4) 字面：纵向渐变 + 顶/底斜面
    for (x, y) in mask:
        base = palette["bands"][y]
        if (x, y - 1) not in mask:
            color = palette["top"] + (255,)
        elif (x, y + 1) not in mask:
            color = palette["bottom"] + (255,)
        elif (x - 1, y) not in mask:
            color = scale_color(base, palette["left"])
        elif (x + 1, y) not in mask:
            color = scale_color(base, palette["right"])
        else:
            color = base + (255,)
        put(origin_x + x, origin_y + y, color)

    return logical_w, logical_h, pixels


def write_png(path, width, height, pixels, scale):
    """最近邻放大后写 PNG（RGBA8）。"""
    rows = []
    for y in range(height):
        row = bytearray()
        for x in range(width):
            row.extend(bytes(pixels[y][x]) * scale)
        scanline = b"\x00" + bytes(row)
        rows.extend([scanline] * scale)
    raw = b"".join(rows)

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    out = b"\x89PNG\r\n\x1a\n"
    out += chunk(b"IHDR", struct.pack(">IIBBBBB", width * scale, height * scale,
                                      8, 6, 0, 0, 0))
    out += chunk(b"IDAT", zlib.compress(raw, 9))
    out += chunk(b"IEND", b"")
    path.write_bytes(out)


def main():
    root = Path(__file__).resolve().parents[1]
    out_dir = root / "graphics" / "ui"
    out_dir.mkdir(parents=True, exist_ok=True)
    for text, palette, name in (
        ("VICTORY", GOLD, "victory.png"),
        ("DEFEAT", GRAY, "defeat.png"),
    ):
        w, h, pixels = render(text, palette)
        path = out_dir / name
        write_png(path, w, h, pixels, SCALE)
        print(f"{path.relative_to(root)}  {w * SCALE}x{h * SCALE}")


if __name__ == "__main__":
    main()
