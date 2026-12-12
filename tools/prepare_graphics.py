from pathlib import Path
import json

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[1]
IMAGES = ROOT / "Images"
ASSETS = ROOT / "assets"
OUT = ROOT / "graphics_verification"
PREFIX = "Gemini_Generated_Image_"


def source(name):
    return Image.open(IMAGES / (PREFIX + name)).convert("RGBA")


def clean_alpha(im, threshold=16, min_area=24):
    arr = np.array(im)
    alpha = arr[:, :, 3]
    solid = np.where(alpha >= threshold, 255, 0).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(solid, 8)
    keep = np.zeros_like(solid)
    for index in range(1, count):
        if stats[index, cv2.CC_STAT_AREA] >= min_area:
            keep[labels == index] = 255
    arr[:, :, 3] = np.where(keep > 0, alpha, 0).astype(np.uint8)
    return Image.fromarray(arr, "RGBA")


def visible_crop(im, threshold=16):
    bbox = im.getchannel("A").point(lambda value: 255 if value >= threshold else 0).getbbox()
    if bbox is None:
        raise ValueError("Image has no visible pixels")
    return im.crop(bbox)


def paste_fit(canvas, im, rect, coverage=1.0, center=None):
    x, y, w, h = rect
    fitted = ImageOps.contain(im, (max(1, round(w * coverage)), max(1, round(h * coverage))), Image.Resampling.LANCZOS)
    if center is None:
        px = round(x + (w - fitted.width) / 2)
        py = round(y + (h - fitted.height) / 2)
    else:
        px = round(center[0] - fitted.width / 2)
        py = round(center[1] - fitted.height / 2)
    canvas.alpha_composite(fitted, (px, py))
    return (px, py, fitted.width, fitted.height)


def save(im, relative):
    path = ASSETS / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, "PNG", optimize=True)
    return str(path.relative_to(ROOT)).replace("\\", "/")


def prepare_transparent(name, threshold=16):
    return visible_crop(clean_alpha(source(name), threshold), threshold)


def prepare_items():
    mapping = {
        "packing_01": "134wt2134wt2134w.png",
        "packing_02": "u94a4ku94a4ku94a.png",
        "packing_03": "u94a4ku94a4ku94a(1).png",
        "packing_04": "u94a4ku94a4ku94a(2).png",
        "packing_05": "u94a4ku94a4ku94a(4).png",
        "packing_06": "u94a4ku94a4ku94a(3).png",
        "wood_01": "wodrdpwodrdpwodr.png",
        "wood_02": "wodrdpwodrdpwodr(1).png",
        "wood_03": "wodrdpwodrdpwodr(2).png",
        "wood_04": "wodrdpwodrdpwodr(3).png",
        "wood_05": "wodrdpwodrdpwodr(4).png",
        "wood_06": "wodrdpwodrdpwodr(5).png",
        "sewing_01": "cm03m3cm03m3cm03(2).png",
        "sewing_02": "cm03m3cm03m3cm03(3).png",
        "sewing_03": "cm03m3cm03m3cm03(4).png",
        "sewing_04": "cm03m3cm03m3cm03(5).png",
        "sewing_05": "cm03m3cm03m3cm03(6).png",
        "sewing_06": "cm03m3cm03m3cm03(7).png",
        "baking_01": "olxw4uolxw4uolxw(1).png",
        "baking_02": "olxw4uolxw4uolxw.png",
        "baking_03": "ix7urix7urix7uri(6).png",
        "baking_04": "ix7urix7urix7uri(5).png",
        "baking_05": "ix7urix7urix7uri(4).png",
        "baking_06": "ix7urix7urix7uri(3).png",
    }
    result = {}
    for item_id, name in mapping.items():
        chain = item_id.rsplit("_", 1)[0]
        obj = prepare_transparent(name)
        canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
        paste_fit(canvas, obj, (0, 0, 1024, 1024), coverage=0.86)
        result[item_id] = {"source": PREFIX + name, "output": save(canvas, f"items/{chain}/{item_id}.png")}
    generators = {
        "workshop_box": "cm03m3cm03m3cm03(8).png",
        "pantry": "ix7urix7urix7uri(2).png",
        "pantry_ready": "ix7urix7urix7uri(1).png",
        "pantry_empty": "ix7urix7urix7uri.png",
    }
    for item_id, name in generators.items():
        if item_id.startswith("pantry"):
            with Image.open(IMAGES / f"{item_id}.png") as im:
                obj = visible_crop(clean_alpha(im.convert("RGBA"), 16, 48), 16)
            name = f"{item_id}.png"
        else:
            obj = prepare_transparent(name)
            name = PREFIX + name
        canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
        paste_fit(canvas, obj, (0, 0, 1024, 1024), coverage=0.86)
        result[item_id] = {"source": name, "output": save(canvas, f"generators/{item_id}.png")}
    return result


def grabcut_rgba(im):
    rgb = np.array(im.convert("RGB"))
    h, w = rgb.shape[:2]
    margin = max(4, round(min(h, w) * 0.025))
    mask = np.zeros((h, w), np.uint8)
    bg_model = np.zeros((1, 65), np.float64)
    fg_model = np.zeros((1, 65), np.float64)
    cv2.grabCut(cv2.cvtColor(rgb, cv2.COLOR_RGB2BGR), mask,
                (margin, margin, w - 2 * margin, h - 2 * margin),
                bg_model, fg_model, 6, cv2.GC_INIT_WITH_RECT)
    foreground = np.where((mask == cv2.GC_FGD) | (mask == cv2.GC_PR_FGD), 255, 0).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(foreground, 8)
    cleaned = np.zeros_like(foreground)
    minimum = max(8, round(h * w * 0.00003))
    for index in range(1, count):
        if stats[index, cv2.CC_STAT_AREA] >= minimum:
            cleaned[labels == index] = 255
    foreground = cv2.morphologyEx(cleaned, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    inside = cv2.distanceTransform(foreground, cv2.DIST_L2, 3)
    outside = cv2.distanceTransform(255 - foreground, cv2.DIST_L2, 3)
    alpha = np.clip((inside - outside + 2.0) / 4.0, 0.0, 1.0)
    border = np.concatenate([rgb[:3].reshape(-1, 3), rgb[-3:].reshape(-1, 3), rgb[:, :3].reshape(-1, 3), rgb[:, -3:].reshape(-1, 3)])
    bg = np.median(border, axis=0)
    a = np.maximum(alpha[:, :, None], 0.04)
    decontaminated = (rgb.astype(float) - (1.0 - a) * bg) / a
    rgba = np.dstack([np.clip(decontaminated, 0, 255).astype(np.uint8), np.round(alpha * 255).astype(np.uint8)])
    return Image.fromarray(rgba, "RGBA")


def prepare_icons():
    names = [
        "icon_board", "icon_workshop", "icon_inventory", "icon_orders",
        "icon_daily", "icon_settings", "icon_coin", "icon_star",
        "icon_experience", "icon_repair", "icon_decor", "icon_rewarded",
        "icon_cloud_save", "icon_back", "icon_close", "icon_confirmed",
    ]
    sheet = source("2qd1mt2qd1mt2qd1.jpeg")
    w, h = sheet.size
    result = {}
    for index, name in enumerate(names):
        col, row = index % 4, index // 4
        box = (round(col * w / 4), round(row * h / 4), round((col + 1) * w / 4), round((row + 1) * h / 4))
        obj = visible_crop(grabcut_rgba(sheet.crop(box)), 8)
        canvas = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        paste_fit(canvas, obj, (0, 0, 256, 256), coverage=0.84)
        result[name] = {"source": PREFIX + "2qd1mt2qd1mt2qd1.jpeg", "output": save(canvas, f"ui/icons/{name}.png")}
    return result


def full_room_layer(name):
    im = clean_alpha(source(name), 16, 48)
    canvas = Image.new("RGBA", (1440, 1440), (0, 0, 0, 0))
    resized = im.resize((1248, 1248), Image.Resampling.LANCZOS)
    canvas.alpha_composite(resized, (96, 96))
    return canvas


def object_room_layer(name, rect, coverage=1.0):
    obj = prepare_transparent(name)
    canvas = Image.new("RGBA", (1440, 1440), (0, 0, 0, 0))
    paste_fit(canvas, obj, rect, coverage)
    return canvas


def prepare_room():
    result = {}
    base = Image.new("RGBA", (1440, 1440), (244, 235, 221, 255))
    architecture = source("j1f13bj1f13bj1f1.jpeg").resize((1248, 1248), Image.Resampling.LANCZOS)
    base.alpha_composite(architecture, (96, 96))
    result["base"] = {"source": PREFIX + "j1f13bj1f13bj1f1.jpeg", "output": save(base, "room/base.png")}
    layers = {
        "floor_damaged": ("fyrfd8fyrfd8fyrf.png", None),
        "floor_clean": ("fyrfd8fyrfd8fyrf(1).png", None),
        "walls_damaged": ("fyrfd8fyrfd8fyrf(2).png", None),
        "walls_repaired": ("fyrfd8fyrfd8fyrf(3).png", None),
        "window_damaged": ("fyrfd8fyrfd8fyrf(4).png", (390, 340, 330, 350)),
        "window_repaired": ("fyrfd8fyrfd8fyrf(5).png", (390, 340, 330, 350)),
        "table": ("fyrfd8fyrfd8fyrf(6).png", (500, 835, 440, 360)),
        "shelf": ("prskpyprskpyprsk(2).png", (1000, 300, 300, 195)),
        "chair": ("prskpyprskpyprsk(3).png", (990, 920, 210, 270)),
        "boxes": ("x3ev54x3ev54x3ev.png", (170, 860, 1100, 410)),
        "lamp": ("prskpyprskpyprsk(4).png", (640, 96, 160, 300)),
        "plant": ("prskpyprskpyprsk(1).png", (330, 1020, 170, 250)),
    }
    for layer, (name, rect) in layers.items():
        canvas = full_room_layer(name) if rect is None else object_room_layer(name, rect)
        result[layer] = {"source": PREFIX + name, "output": save(canvas, f"room/{layer}.png")}
    finishing = Image.new("RGBA", (1440, 1440), (0, 0, 0, 0))
    details = clean_alpha(source("prskpyprskpyprsk(6).png"), 16, 48)
    for crop_box, rect in [
        ((1430, 530, 1700, 700), (1080, 305, 170, 90)),
        ((1250, 710, 1675, 890), (1030, 405, 240, 100)),
        ((1020, 950, 1370, 1200), (635, 890, 180, 120)),
    ]:
        obj = visible_crop(details.crop(crop_box))
        paste_fit(finishing, obj, rect)
    result["finishing"] = {"source": PREFIX + "prskpyprskpyprsk(6).png", "output": save(finishing, "room/finishing.png")}
    return result


def prepare_decor():
    families = {
        "rug": ("ffrcmoffrcmoffrc", (320, 940, 800, 370)),
        "wall_art": ("g896agg896agg896", (200, 340, 180, 260)),
        "curtains": ("xcl8w5xcl8w5xcl8", (345, 295, 450, 440)),
        "tabletop": ("t4sf30t4sf30t4sf", (555, 875, 330, 140)),
        "lamp": ("19vqq119vqq119vq", (615, 265, 206, 126)),
    }
    variants = [("sage", ""), ("terracotta", "(1)"), ("craft", "(2)")]
    result = {}
    for family, (stem, rect) in families.items():
        for variant, suffix in variants:
            name = f"{stem}{suffix}.jpeg"
            obj = visible_crop(grabcut_rgba(source(name)), 8)
            canvas = Image.new("RGBA", (1440, 1440), (0, 0, 0, 0))
            paste_fit(canvas, obj, rect)
            decor_id = f"{family}_{variant}"
            result[decor_id] = {"source": PREFIX + name, "output": save(canvas, f"room/decor/{decor_id}.png")}
    return result


def contact_sheet(paths, output, columns, cell, label_height=34):
    font = ImageFont.truetype("C:/Windows/Fonts/arial.ttf", max(13, cell // 18))
    rows = (len(paths) + columns - 1) // columns
    sheet = Image.new("RGB", (columns * cell, rows * (cell + label_height)), (237, 231, 220))
    draw = ImageDraw.Draw(sheet)
    for index, path in enumerate(paths):
        im = Image.open(path).convert("RGBA")
        thumb = ImageOps.contain(im, (cell - 12, cell - 12), Image.Resampling.LANCZOS)
        tile = Image.new("RGBA", thumb.size, (207, 202, 193, 255))
        tile.alpha_composite(thumb)
        x = (index % columns) * cell
        y = (index // columns) * (cell + label_height)
        sheet.paste(tile.convert("RGB"), (x + (cell - thumb.width) // 2, y + (cell - thumb.height) // 2))
        draw.text((x + 5, y + cell + 4), path.stem, fill=(50, 40, 32), font=font)
    output.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(output, "PNG")


def main():
    OUT.mkdir(exist_ok=True)
    manifest = {"items_generators": prepare_items(), "icons": prepare_icons(), "room": prepare_room(), "decor": prepare_decor()}
    (OUT / "prepared_manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    item_paths = [ROOT / entry["output"] for entry in manifest["items_generators"].values()]
    icon_paths = [ROOT / entry["output"] for entry in manifest["icons"].values()]
    room_paths = [ROOT / entry["output"] for entry in manifest["room"].values()]
    decor_paths = [ROOT / entry["output"] for entry in manifest["decor"].values()]
    contact_sheet(item_paths, OUT / "items_contact.png", 7, 180)
    contact_sheet(icon_paths, OUT / "icons_contact.png", 4, 220)
    contact_sheet(room_paths, OUT / "room_layers_contact.png", 5, 240)
    contact_sheet(decor_paths, OUT / "decor_contact.png", 5, 240)
    print(f"Prepared {len(item_paths)} items/generators, {len(icon_paths)} icons, {len(room_paths)} room layers, {len(decor_paths)} decor files")


if __name__ == "__main__":
    main()
