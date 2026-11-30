"""Builds ios/Runner/Assets.xcassets/AppIconOpen.appiconset — the open edition's
iOS icon, the same identity as android ic_launcher_open.png: emerald, a gold
frame, the Manara artwork, and a gold ribbon reading "منارة المعرفة".

iOS masks the corners itself and the App Store rejects an icon with alpha, so
this one is a full-bleed opaque square. The standard edition's AppIcon set is
not touched; the open edition's iOS workflow points the build at this set.

    PYTHONPATH=<dir with arabic_reshaper + python-bidi> \
      py -3 tool/build_open_ios_icon.py <bold Arabic TTF, e.g. C:/Windows/Fonts/tahomabd.ttf>
"""
import json
import shutil
import sys
from pathlib import Path

import arabic_reshaper
from bidi.algorithm import get_display
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).parent))
from build_launcher_icon import compose  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
TARGET = ROOT / "ios/Runner/Assets.xcassets/AppIconOpen.appiconset"
S = 1024


def gradient(size, top, bottom):
    g = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(g)
    for y in range(size):
        t = y / (size - 1)
        d.line([(0, y), (size, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return g


def build(font_path: str) -> Image.Image:
    canvas = gradient(S, (6, 95, 70), (16, 185, 129)).convert("RGBA")
    d = ImageDraw.Draw(canvas)
    inset = 46
    d.rounded_rectangle([inset, inset, S - inset, S - inset], radius=190, outline=(251, 191, 36, 255), width=30)

    art = compose()
    a = art.resize((int(S * 0.74), int(S * 0.74)), Image.LANCZOS)
    canvas.alpha_composite(a, ((S - a.width) // 2, int(S * 0.07)))

    rib_h = int(S * 0.19)
    top = S - inset - rib_h - 60
    d = ImageDraw.Draw(canvas)
    d.rounded_rectangle([inset + 90, top, S - inset - 90, top + rib_h], radius=rib_h // 2,
                        fill=(251, 191, 36, 255), outline=(255, 255, 255, 255), width=12)
    text = get_display(arabic_reshaper.reshape("منارة المعرفة"))
    max_w = (S - 2 * inset - 180) * 0.86
    size = int(rib_h * 0.80)
    while True:
        font = ImageFont.truetype(font_path, size)
        box = d.textbbox((0, 0), text, font=font)
        if box[2] - box[0] <= max_w or size <= 10:
            break
        size -= 2
    tw, th = box[2] - box[0], box[3] - box[1]
    d.text(((S - tw) / 2 - box[0], top + (rib_h - th) / 2 - box[1]), text, font=font, fill=(6, 78, 59, 255))
    return canvas.convert("RGB")


def main() -> None:
    icon = build(sys.argv[1])
    if TARGET.exists():
        shutil.rmtree(TARGET)
    TARGET.mkdir(parents=True)
    contents = json.loads((SOURCE / "Contents.json").read_text(encoding="utf-8"))
    for image in contents["images"]:
        points = float(image["size"].split("x")[0])
        scale = int(image["scale"].rstrip("x"))
        px = round(points * scale)
        icon.resize((px, px), Image.LANCZOS).save(TARGET / image["filename"], optimize=True)
    (TARGET / "Contents.json").write_text(json.dumps(contents), encoding="utf-8")
    print("wrote", TARGET, len(contents["images"]), "icons")


if __name__ == "__main__":
    main()
