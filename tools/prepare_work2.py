from pathlib import Path
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import prepare_graphics as base

ROOT = base.ROOT


def prepare_pantry():
    for name in ["pantry", "pantry_ready", "pantry_empty"]:
        with Image.open(ROOT / "Images" / f"{name}.png") as im:
            obj = base.visible_crop(base.clean_alpha(im.convert("RGBA"), 16, 48), 16)
        canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
        base.paste_fit(canvas, obj, (0, 0, 1024, 1024), coverage=0.86)
        base.save(canvas, f"generators/{name}.png")


def prepare_launcher():
    with Image.open(ROOT / "Images" / "иконка_приложения_исходник.jpeg") as im:
        source = im.convert("RGBA")
    base.save(source.resize((1024, 1024), Image.Resampling.LANCZOS), "icons/app_icon.png")
    base.save(source.resize((192, 192), Image.Resampling.LANCZOS), "icons/launcher_main_192.png")
    base.save(source.resize((432, 432), Image.Resampling.LANCZOS), "icons/launcher_fg_432.png")
    rgb = np.array(source.convert("RGB"))
    border = np.concatenate([rgb[:32].reshape(-1, 3), rgb[-32:].reshape(-1, 3), rgb[:, :32].reshape(-1, 3), rgb[:, -32:].reshape(-1, 3)])
    color = tuple(np.median(border, axis=0).astype(int).tolist()) + (255,)
    base.save(Image.new("RGBA", (432, 432), color), "icons/launcher_bg_432.png")


def prepare_window_shift():
    for layer, source_name in [
        ("window_damaged", "fyrfd8fyrfd8fyrf(4).png"),
        ("window_repaired", "fyrfd8fyrfd8fyrf(5).png"),
    ]:
        canvas = base.object_room_layer(source_name, (390, 340, 330, 350))
        base.save(canvas, f"room/{layer}.png")
    for variant in ["sage", "terracotta", "craft"]:
        path = ROOT / "assets/room/decor" / f"curtains_{variant}.png"
        obj = base.visible_crop(Image.open(path).convert("RGBA"), 8)
        canvas = Image.new("RGBA", (1440, 1440), (0, 0, 0, 0))
        base.paste_fit(canvas, obj, (345, 295, 450, 440))
        base.save(canvas, f"room/decor/curtains_{variant}.png")


if __name__ == "__main__":
    prepare_pantry()
    prepare_launcher()
    prepare_window_shift()
    print("Prepared pantry states, final launcher and shifted window layers")
