"""Cut the Emberleap mark out of the app icon as flat one-colour loading layers.

Usage: make_loading_mark.py <icon source> [--android <android repo>]

The icon source is the 2048 px paper-cut artwork (vault Products/Emberleap/
icon-2026-09/v4-paper.png). The mark is split by colour into three flat
layers, each a solid template image (white with alpha, tinted by the app):

  flame        the orange-to-yellow flame on top
  leaves-light the pale sage leaves
  leaves-dark  the deep teal leaves

The app gives each layer its own gray. The paper texture and fold shading are
dropped on purpose: kept as shades of gray (the first version) they read as
brushed metal, the look the new icon replaced.

Writes SnapRoute/Assets.xcassets/LoadingFlame, LoadingLeavesLight and
LoadingLeavesDark and, with --android, the matching loading_*.png drawables.
Needs Pillow.
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageStat

# A point inside the mark's stem, in the 2048 px source.
SEED = (715, 1490)
POINT_SIZE = 96
LAYERS = {
    "flame": ("LoadingFlame", "loading_flame"),
    "leaves-light": ("LoadingLeavesLight", "loading_leaves_light"),
    "leaves-dark": ("LoadingLeavesDark", "loading_leaves_dark"),
}


def mark_mask(src):
    """The mark's outline: saturated colour on near-neutral paper, connected to its stem."""
    paper = tuple(int(v) for v in ImageStat.Stat(src.crop((0, 0, 60, 60))).median)
    saturation = src.convert("HSV").getchannel("S")
    difference = ImageChops.difference(src, Image.new("RGB", src.size, paper)).convert("L")
    raw = ImageChops.lighter(saturation.point(lambda v: 255 if v > 77 else 0),
                             difference.point(lambda v: 255 if v > 60 else 0))
    # Close the pale spots inside the leaves; keep only what touches the stem,
    # so paper specks fall away.
    closed = raw.filter(ImageFilter.MaxFilter(21)).filter(ImageFilter.MinFilter(21))
    if closed.getpixel(SEED) != 255:
        raise SystemExit("the seed point is not inside the mark; the artwork changed, move SEED")
    ImageDraw.floodfill(closed, SEED, 128)
    return closed.point(lambda v: 255 if v == 128 else 0)


def split_layers(src, mask):
    """Flame by hue, then the leaves by brightness. Mode filters smooth the
    region borders so each layer is a clean flat shape."""
    hue, _, value = src.filter(ImageFilter.MedianFilter(9)).convert("HSV").split()
    # Pillow's hue runs 0-255 for 0-360 degrees: red to yellow is under ~56 degrees.
    flame = hue.point(lambda h: 255 if h < 40 or h > 240 else 0)
    flame = ImageChops.multiply(flame, mask).filter(ImageFilter.ModeFilter(25))
    leaves = ImageChops.subtract(mask, flame)
    dark = ImageChops.multiply(value.point(lambda v: 255 if v < 120 else 0), leaves)
    dark = dark.filter(ImageFilter.ModeFilter(25))
    light = ImageChops.subtract(leaves, dark)
    return {"flame": flame, "leaves-light": light, "leaves-dark": dark}


def framed(region, mask):
    """One layer as a square white-with-alpha image, all layers on the same frame."""
    edge = mask.filter(ImageFilter.GaussianBlur(2))
    alpha = ImageChops.multiply(region, edge)
    bbox = mask.getbbox()
    alpha = alpha.crop(bbox)
    side = max(alpha.size) + 48
    canvas = Image.new("RGBA", (side, side), (255, 255, 255, 0))
    layer = Image.new("RGBA", alpha.size, (255, 255, 255, 0))
    layer.putalpha(alpha)
    canvas.paste(layer, ((side - alpha.size[0]) // 2, (side - alpha.size[1]) // 2))
    return canvas


def write_imageset(folder, image):
    folder.mkdir(exist_ok=True)
    for old in folder.glob("*.png"):
        old.unlink()
    images = []
    for scale in (1, 2, 3):
        name = f"{folder.stem}@{scale}x.png"
        image.resize((POINT_SIZE * scale, POINT_SIZE * scale), Image.LANCZOS).save(folder / name)
        images.append({"idiom": "universal", "scale": f"{scale}x", "filename": name})
    (folder / "Contents.json").write_text(json.dumps({
        "images": images,
        "info": {"author": "xcode", "version": 1},
        "properties": {"template-rendering-intent": "template"},
    }, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source")
    parser.add_argument("--android")
    args = parser.parse_args()

    src = Image.open(args.source).convert("RGB")
    mask = mark_mask(src)
    layers = {name: framed(region, mask) for name, region in split_layers(src, mask).items()}

    catalog = Path(__file__).resolve().parent.parent / "SnapRoute/Assets.xcassets"
    for name, (asset, drawable) in LAYERS.items():
        write_imageset(catalog / f"{asset}.imageset", layers[name])
        print("wrote", asset)
        if args.android:
            folder = Path(args.android) / "app/src/main/res/drawable-nodpi"
            folder.mkdir(exist_ok=True)
            layers[name].resize((POINT_SIZE * 4, POINT_SIZE * 4), Image.LANCZOS).save(folder / f"{drawable}.png")
            print("wrote", drawable)


if __name__ == "__main__":
    main()
