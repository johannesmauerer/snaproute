"""Cut the Emberleap mark out of the app icon as a one-colour loading image.

Usage: make_loading_mark.py <icon source> [--android <android repo>]

The icon source is the 2048 px paper-cut artwork (vault Products/Emberleap/
icon-2026-09/v4-paper.png). Writes SnapRoute/Assets.xcassets/LoadingMark
(a template image: white with alpha, tinted by the app) and, with --android,
app/src/main/res/drawable-nodpi/loading_mark.png there.

The mark's paper layers survive as lighter and darker alpha, so one tint
colour still shows the leaves and the flame. Needs Pillow.
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps, ImageStat

# A point inside the mark's stem, in the 2048 px source.
SEED = (715, 1490)
POINT_SIZE = 96


def cut_out(source):
    src = Image.open(source).convert("RGB")
    paper = tuple(int(v) for v in ImageStat.Stat(src.crop((0, 0, 60, 60))).median)

    # The mark is saturated colour on near-neutral paper; fibres in the paper are not.
    saturation = src.convert("HSV").getchannel("S")
    difference = ImageChops.difference(src, Image.new("RGB", src.size, paper)).convert("L")
    raw = ImageChops.lighter(saturation.point(lambda v: 255 if v > 77 else 0),
                             difference.point(lambda v: 255 if v > 60 else 0))
    # Close the pale spots inside the leaves, then keep only the mark itself:
    # everything connected to its stem. Paper specks fall away.
    closed = raw.filter(ImageFilter.MaxFilter(21)).filter(ImageFilter.MinFilter(21))
    if closed.getpixel(SEED) != 255:
        raise SystemExit("the seed point is not inside the mark; the artwork changed, move SEED")
    ImageDraw.floodfill(closed, SEED, 128)
    mask = closed.point(lambda v: 255 if v == 128 else 0).filter(ImageFilter.GaussianBlur(2))
    bbox = mask.point(lambda v: 255 if v > 128 else 0).getbbox()

    # Tone: darker layers get more alpha, lighter ones less.
    luminance = ImageOps.autocontrast(src.convert("L").crop(bbox), cutoff=2)
    tone = luminance.point(lambda v: int(255 * (0.45 + 0.55 * (1 - v / 255))))
    alpha = ImageChops.multiply(tone, mask.crop(bbox))
    mark = Image.new("RGBA", alpha.size, (255, 255, 255, 0))
    mark.putalpha(alpha)

    pad = 24
    side = max(alpha.size) + 2 * pad
    canvas = Image.new("RGBA", (side, side), (255, 255, 255, 0))
    canvas.paste(mark, ((side - alpha.size[0]) // 2, (side - alpha.size[1]) // 2))
    return canvas


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source")
    parser.add_argument("--android")
    args = parser.parse_args()
    mark = cut_out(args.source)

    imageset = Path(__file__).resolve().parent.parent / "SnapRoute/Assets.xcassets/LoadingMark.imageset"
    imageset.mkdir(exist_ok=True)
    images = []
    for scale in (1, 2, 3):
        name = f"loading-mark@{scale}x.png"
        mark.resize((POINT_SIZE * scale, POINT_SIZE * scale), Image.LANCZOS).save(imageset / name)
        images.append({"idiom": "universal", "scale": f"{scale}x", "filename": name})
    (imageset / "Contents.json").write_text(json.dumps({
        "images": images,
        "info": {"author": "xcode", "version": 1},
        "properties": {"template-rendering-intent": "template"},
    }, indent=2) + "\n")
    print("wrote", imageset)

    if args.android:
        drawable = Path(args.android) / "app/src/main/res/drawable-nodpi"
        drawable.mkdir(exist_ok=True)
        mark.resize((POINT_SIZE * 4, POINT_SIZE * 4), Image.LANCZOS).save(drawable / "loading_mark.png")
        print("wrote", drawable / "loading_mark.png")


if __name__ == "__main__":
    main()
