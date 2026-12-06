"""Generate Gathermap's branding images from the square master logo.

Usage (from the repo root, needs Pillow + numpy):

    python3 tool/branding/generate_logo_assets.py path/to/gathermap.png

The master is a flat-colour square: an orange mascot and ring over a cream
sky and a green/teal globe. Outputs:

    assets/branding/gathermap_icon.png    full square logo, 1024 px, no alpha
    assets/branding/gathermap_mascot.png  mascot + ring only, transparent
    assets/launcher/adaptive_foreground.png  mascot inside Android's adaptive
                                             icon safe zone (also monochrome)
    assets/launcher/splash_android12.png     mascot inside Android 12's
                                             circular splash-icon mask
    assets/launcher/splash.png               mascot for the other native
                                             launch screens (160 dp)

The mascot is cut out by modelling every pixel as the logo orange blended over
one of the known background colours and keeping the blend factor as alpha.
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ORANGE = (255, 128, 0)
BACKGROUNDS = [(255, 244, 163), (143, 255, 141), (101, 223, 199)]
SIZE = 1024


def extract_mascot(master: Image.Image) -> Image.Image:
    px = np.asarray(master.convert("RGB"), dtype=np.float32)
    orange = np.array(ORANGE, dtype=np.float32)

    best_alpha = best_err = None
    for colour in BACKGROUNDS:
        bg = np.array(colour, dtype=np.float32)
        d = orange - bg
        a = np.clip(((px - bg) * d).sum(axis=-1) / float((d * d).sum()), 0, 1)
        err = np.sqrt(((px - (bg + a[..., None] * d)) ** 2).sum(axis=-1))
        if best_err is None:
            best_alpha, best_err = a, err
        else:
            better = err < best_err
            best_alpha = np.where(better, a, best_alpha)
            best_err = np.where(better, err, best_err)

    # Edges between two background colours (e.g. green/teal) can project onto
    # the orange axis; only keep alpha next to genuinely solid orange pixels.
    solid = Image.fromarray(((best_alpha > 0.9) * 255).astype(np.uint8), "L")
    near = np.asarray(solid.filter(ImageFilter.MaxFilter(9))) > 0
    alpha = np.where(near & (best_err < 25), best_alpha, 0.0)
    alpha[alpha < 0.04] = 0.0
    alpha[alpha > 0.96] = 1.0

    rgba = np.zeros(px.shape[:2] + (4,), dtype=np.uint8)
    rgba[..., :3] = ORANGE
    rgba[..., 3] = np.round(alpha * 255).astype(np.uint8)
    mascot = Image.fromarray(rgba, "RGBA")
    return mascot.crop(mascot.getbbox())


def centred(mascot: Image.Image, height_ratio: float) -> Image.Image:
    """Mascot centred on a transparent SIZE square, [height_ratio] tall."""
    w, h = mascot.size
    th = round(SIZE * height_ratio)
    tw = round(w * th / h)
    canvas = Image.new("RGBA", (SIZE, SIZE), ORANGE + (0,))
    canvas.paste(
        mascot.resize((tw, th), Image.LANCZOS),
        ((SIZE - tw) // 2, (SIZE - th) // 2),
    )
    return canvas


def main() -> None:
    master = Image.open(sys.argv[1])
    root = Path(__file__).resolve().parents[2]
    branding = root / "assets" / "branding"
    launcher = root / "assets" / "launcher"
    branding.mkdir(parents=True, exist_ok=True)
    launcher.mkdir(parents=True, exist_ok=True)

    master.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS).save(
        branding / "gathermap_icon.png", optimize=True
    )

    mascot = extract_mascot(master)
    centred(mascot, 0.94).save(branding / "gathermap_mascot.png", optimize=True)
    # Adaptive icons show a 66/108 circle; a 0.6-wide mascot fits it at 0.5.
    centred(mascot, 0.50).save(
        launcher / "adaptive_foreground.png", optimize=True
    )
    # Android 12 splash icons are masked to a 192/288 circle.
    centred(mascot, 0.55).save(launcher / "splash_android12.png", optimize=True)
    # Pre-12 Android, iOS and web launch screens read the image as @4x:
    # 640 px is a 160 dp logo, matched by the in-app SplashScreen.
    centred(mascot, 0.94).resize((640, 640), Image.LANCZOS).save(
        launcher / "splash.png", optimize=True
    )


if __name__ == "__main__":
    main()
