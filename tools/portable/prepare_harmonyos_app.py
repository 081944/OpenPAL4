"""Prepare a clean HarmonyOS DevEco project without signatures or game assets.

Generates:
  * ohos-app/build-profile.json5 from build-profile.json5.template if absent
    (never writes signing credentials)
  * AppScope/resources/base/media/app_icon.png, a distributable placeholder icon
    (not extracted from the game; overwritten only when missing)
  * entry/src/main/resources/rawfile/steam/{cpks.txt,ui.tsv,hd-ui.json} indexes
"""
import argparse
from pathlib import Path
import struct
import sys
import zlib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
APP = ROOT / "game/ports/harmonyos/ohos-app"
sys.path.insert(0, str(HERE))
import stage_harmonyos_steam


def png_chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)


def make_placeholder_icon(path: Path):
    size = 64
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            # Rounded square blue badge with a white "P" glyph.
            corner = (x < 10 or x >= 54) and (y < 10 or y >= 54)
            in_badge = not corner and 4 <= x < 60 and 4 <= y < 60
            letter_p = ((20 <= x < 27 and 14 <= y < 50) or
                        (20 <= x < 40 and 14 <= y < 21) or
                        (35 <= x < 42 and 14 <= y < 35) or
                        (20 <= x < 40 and 29 <= y < 36))
            if letter_p:
                rgba = (255, 255, 255, 255)
            elif in_badge:
                rgba = (26, 86, 168, 255)
            else:
                rgba = (0, 0, 0, 0)
            row.extend(rgba)
        rows.append(bytes(row))
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    png = (b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", ihdr) +
           png_chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + png_chunk(b"IEND", b""))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def prepare(ui_dir: Path | None = None):
    template = APP / "build-profile.json5.template"
    profile = APP / "build-profile.json5"
    if not profile.is_file():
        if not template.is_file():
            raise FileNotFoundError(template)
        profile.write_bytes(template.read_bytes())
    icon = APP / "AppScope/resources/base/media/app_icon.png"
    if not icon.is_file():
        make_placeholder_icon(icon)
    stage_harmonyos_steam.stage(ui_dir, stage_harmonyos_steam.DEFAULT_RAWFILE)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ui-dir", "--prepared", type=Path,
                        help="Optional prepared HD UI directory to generate ui.tsv")
    args = parser.parse_args()
    prepare(args.ui_dir)
