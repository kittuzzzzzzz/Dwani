#!/usr/bin/env python3
"""Regenerate all Spotune launcher icons from the branding source.

The source icon is stored as base64 text
(assets/branding/spotune-icon-1024.png.b64) so it can travel through
text-only tooling; this script decodes it and writes every platform
icon size. CI runs it before each platform build. Run locally with:

    pip install pillow && python tool/generate_icons.py
"""
import base64
import io
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def rounded(icon, size, radius_ratio=0.22):
    fg = icon.resize((size, size), Image.LANCZOS).convert("RGBA")
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, size - 1, size - 1], radius=int(size * radius_ratio), fill=255
    )
    fg.putalpha(mask)
    return fg


def main():
    with open(os.path.join(ROOT, "assets/branding/spotune-icon-1024.png.b64")) as f:
        raw = base64.b64decode(f.read())
    icon = Image.open(io.BytesIO(raw)).convert("RGB")

    def save(im, rel, size):
        path = os.path.join(ROOT, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        im.resize((size, size), Image.LANCZOS).save(path)
        print(rel, size)

    # Android legacy launcher icons (full bleed)
    for density, size in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96),
                          ("xxhdpi", 144), ("xxxhdpi", 192)]:
        save(icon, f"android/app/src/main/res/mipmap-{density}/ic_launcher.png", size)

    # Android adaptive-icon foreground (72% on transparent, safe zone)
    for density, size in [("mdpi", 108), ("hdpi", 162), ("xhdpi", 216),
                          ("xxhdpi", 324), ("xxxhdpi", 432)]:
        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        inner = int(size * 0.72)
        fg = rounded(icon, inner)
        canvas.paste(fg, ((size - inner) // 2, (size - inner) // 2), fg)
        path = os.path.join(
            ROOT, f"android/app/src/main/res/drawable-{density}/ic_launcher_foreground.png")
        canvas.save(path)
        print(path, size)

    # iOS app icons + launch image
    ios_dir = os.path.join(ROOT, "ios/Runner/Assets.xcassets/AppIcon.appiconset")
    for name in os.listdir(ios_dir):
        if name.endswith(".png"):
            spec = name.replace("Icon-App-", "").replace(".png", "")
            points, scale = spec.split("@")
            px = int(round(float(points.split("x")[0]) * int(scale[0])))
            save(icon, f"ios/Runner/Assets.xcassets/AppIcon.appiconset/{name}", px)
    for suffix, size in [("", 140), ("@2x", 280), ("@3x", 420)]:
        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        inner = int(size * 0.85)
        fg = rounded(icon, inner)
        canvas.paste(fg, ((size - inner) // 2, (size - inner) // 2), fg)
        canvas.save(os.path.join(
            ROOT, f"ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage{suffix}.png"))

    # Windows .ico
    icon.save(
        os.path.join(ROOT, "windows/runner/resources/app_icon.ico"),
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64),
               (128, 128), (256, 256)],
    )

    # In-app / README logo (internal filename kept for stability)
    rounded(icon, 512, radius_ratio=112 / 512).save(
        os.path.join(ROOT, "assets/images/dwani_logo.png"))
    print("done")


if __name__ == "__main__":
    main()
