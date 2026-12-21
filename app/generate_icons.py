"""Tum platform ikonlarini tek ozgun kaynaktan uretir.

Kaynak: references/app icon/odak-kampi-isaret-1024.png (seffaf zemin). O dosya
scripts/brand_icon.py ile tamamen kodla cizilir; stok gorsel yoktur.

Calistirma (depo kokunden):
  python3 scripts/brand_icon.py && python3 app/generate_icons.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

APP = Path(__file__).resolve().parent
SOURCE = APP.parent / "references" / "app icon" / "odak-kampi-isaret-1024.png"

DENSITIES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
# Android adaptive zemin rengi values/colors.xml'de (stable #FFFFFF, beta #FFF3E0).
BG = {"stable": (255, 255, 255, 255), "beta": (255, 243, 224, 255)}
BETA_MARK = (220, 50, 50, 255)


def load_mark() -> Image.Image:
    img = Image.open(SOURCE).convert("RGBA")
    return img.crop(img.split()[3].getbbox())


def fit(mark: Image.Image, size: int, box: float, bg=(0, 0, 0, 0)) -> Image.Image:
    """Isareti size x size tuvalin ortasinda box orani kadar alana sigdirir."""
    out = Image.new("RGBA", (size, size), bg)
    target = size * box
    scale = target / max(mark.size)
    w, h = max(1, round(mark.width * scale)), max(1, round(mark.height * scale))
    art = mark.resize((w, h), Image.LANCZOS)
    out.alpha_composite(art, ((size - w) // 2, (size - h) // 2))
    return out


def beta_corner(img: Image.Image, frac: float) -> None:
    s = img.width
    ImageDraw.Draw(img).polygon(
        [(s, s - int(s * frac)), (s - int(s * frac), s), (s, s)], fill=BETA_MARK
    )


def android(mark: Image.Image) -> None:
    for flavor, bg in BG.items():
        for density, size in DENSITIES.items():
            out_dir = APP / f"android/app/src/{flavor}/res/mipmap-{density}"
            out_dir.mkdir(parents=True, exist_ok=True)

            legacy = fit(mark, size, 0.62, bg)
            if flavor == "beta":
                beta_corner(legacy, 0.4)
            mask = Image.new("L", (size, size), 0)
            ImageDraw.Draw(mask).ellipse((0, 0, size, size), fill=255)
            legacy.putalpha(mask)
            legacy.save(out_dir / "ic_launcher.png", optimize=True)

            # 108dp tuval; isaret 66dp guvenli dairenin icinde kalir.
            fg_size = size * 108 // 48
            fg = fit(mark, fg_size, 58 / 108)
            if flavor == "beta":
                beta_corner(fg, 0.35)
            fg.save(out_dir / "ic_launcher_foreground.png", optimize=True)

    # Bildirim kucuk ikonu: beyaz siluet (Android yalniz alfayi kullanir).
    for density, size in DENSITIES.items():
        s = size // 2
        sil = fit(mark, s, 0.92)
        white = Image.new("RGBA", sil.size, (255, 255, 255, 0))
        white.putalpha(sil.split()[3])
        out = APP / f"android/app/src/main/res/drawable-{density}/ic_stat_focus_camp.png"
        white.save(out, optimize=True)


def ios(mark: Image.Image) -> None:
    folder = APP / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    big = fit(mark, 1024, 0.74, (255, 255, 255, 255)).convert("RGB")
    for png in folder.glob("Icon-App-*.png"):
        # Ad bicimi: Icon-App-<pt>x<pt>@<n>x.png
        pt, scale = png.stem[len("Icon-App-"):].split("@")
        px = round(float(pt.split("x")[0]) * int(scale.rstrip("x")))
        big.resize((px, px), Image.LANCZOS).save(png, optimize=True)


def web(mark: Image.Image) -> None:
    white = (255, 255, 255, 255)
    fit(mark, 32, 0.94).save(APP / "web/favicon.png", optimize=True)
    icons = APP / "web/icons"
    for size in (192, 512):
        fit(mark, size, 0.76, white).convert("RGB").save(icons / f"Icon-{size}.png", optimize=True)
        # Maskable: guvenli alan merkezdeki %80 daire; isaret onun icinde.
        fit(mark, size, 0.56, white).convert("RGB").save(
            icons / f"Icon-maskable-{size}.png", optimize=True
        )
    fit(mark, 180, 0.74, white).convert("RGB").save(icons / "apple-touch-icon.png", optimize=True)


def windows(mark: Image.Image) -> None:
    res = APP / "windows/runner/resources"
    # Store kutucuklari bu dosyadan uretilir (pubspec msix_config.logo_path).
    # Seffaf zemin, her kenarda bosluk: kutucuk kenarina tasma yok (10.1.1.11).
    fit(mark, 2048, 0.84).save(res / "store_logo.png", optimize=True)
    sizes = [(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    fit(mark, 256, 0.94).save(res / "app_icon.ico", sizes=sizes)


def make_icons() -> None:
    mark = load_mark()
    android(mark)
    ios(mark)
    web(mark)
    windows(mark)
    print("Done generating icons.")


if __name__ == "__main__":
    make_icons()
