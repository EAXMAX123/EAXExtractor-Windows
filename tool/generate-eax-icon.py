"""Package the EAX artwork as Android launcher and Flutter icon resources."""

from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageOps


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "artwork" / "EAX提取器-用户选定图标.png"
RES = ROOT / "android/app/src/main/res"
BACKGROUND = "#000000"
ADAPTIVE_SIZE = 648
SAFE_DIAMETER = 396  # 66 dp out of the 108 dp layer.
DENSITIES = (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192))


def placed(image: Image.Image, canvas_size: int, content_size: int) -> Image.Image:
    result = Image.new("RGBA", (canvas_size, canvas_size))
    artwork = ImageOps.contain(image, (content_size, content_size), Image.Resampling.LANCZOS)
    result.alpha_composite(artwork, ((canvas_size - artwork.width) // 2, (canvas_size - artwork.height) // 2))
    return result


def round_tile(art: Image.Image, size: int) -> Image.Image:
    image = Image.new("RGBA", (512, 512), BACKGROUND)
    image.alpha_composite(placed(art, 512, 430))
    clip = Image.new("L", image.size)
    ImageDraw.Draw(clip).ellipse((0, 0, image.width - 1, image.height - 1), fill=255)
    image.putalpha(clip)
    return image.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    with Image.open(SOURCE) as original:
        art = original.convert("RGBA")
    foreground = placed(art, ADAPTIVE_SIZE, 344)
    safe = Image.new("L", foreground.size)
    inset = (ADAPTIVE_SIZE - SAFE_DIAMETER) // 2
    ImageDraw.Draw(safe).ellipse((inset, inset, ADAPTIVE_SIZE - inset - 1, ADAPTIVE_SIZE - inset - 1), fill=255)
    # The black matte can extend outside the safe zone. Keep the artwork's
    # visible white border and symbols inside it.
    luminance = ImageChops.multiply(ImageOps.grayscale(foreground), foreground.getchannel("A"))
    visible = luminance.point(lambda light: 255 if light > 100 else 0)
    if ImageChops.subtract(visible, safe).getbbox():
        raise ValueError("Launcher foreground exceeds the circular safe zone")

    monochrome = Image.new("RGBA", foreground.size, "white")
    monochrome.putalpha(luminance.point(lambda light: max(0, min(255, (light - 28) * 255 // 200))))
    adaptive_dir = RES / "drawable-nodpi"
    foreground.save(adaptive_dir / "app_icon_foreground.png", optimize=True)
    monochrome.save(adaptive_dir / "app_icon_monochrome.png", optimize=True)

    app_icon = art.resize((512, 512), Image.Resampling.LANCZOS)
    app_icon.save(adaptive_dir / "app_icon_legacy.png", optimize=True)
    app_icon.save(ROOT / "assets/icons/app.png", optimize=True)
    for density, size in DENSITIES:
        directory = RES / f"mipmap-{density}"
        art.resize((size, size), Image.Resampling.LANCZOS).save(directory / "ic_launcher.png", optimize=True)
        round_tile(art, size).save(directory / "ic_launcher_round.png", optimize=True)


if __name__ == "__main__":
    main()
