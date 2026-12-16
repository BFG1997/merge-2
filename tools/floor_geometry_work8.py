from pathlib import Path
import json
import shutil
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
ROOM = ROOT / "assets" / "room"
OUT = ROOT / "graphics_verification" / "work8_screenshots"
SIZE = (1440, 1440)


def load(name):
    image = Image.open(ROOM / f"{name}.png").convert("RGBA")
    if image.size != SIZE:
        raise ValueError(f"{name}: {image.size}")
    return image


def compose(layers):
    result = Image.new("RGBA", SIZE)
    for name in layers:
        result.alpha_composite(load(name))
    return result


def mask_stats(name):
    rgba = np.asarray(load(name))
    alpha = rgba[:, :, 3]
    stats = {"size": list(SIZE), "mode": "RGBA"}
    for threshold in (0, 8, 128, 250):
        ys, xs = np.where(alpha > threshold)
        stats[f"alpha_gt_{threshold}"] = {
            "count": int(xs.size),
            "bbox": [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1],
        }
    return stats


def capture_before():
    OUT.mkdir(parents=True, exist_ok=True)
    source = OUT / "before_assets"
    source.mkdir(exist_ok=True)
    for name in ("floor_damaged", "floor_clean"):
        load(name).save(source / f"{name}.png")
    initial = compose(["base", "floor_damaged", "walls_damaged", "window_damaged", "boxes"])
    clean = compose(["base", "floor_clean", "walls_damaged", "window_damaged"])
    initial.save(OUT / "00_canvas_damaged_before.png")
    clean.save(OUT / "01_canvas_clean_before.png")
    crop_box = (160, 760, 1280, 1330)
    initial.crop(crop_box).save(OUT / "02_floor_damaged_before_crop.png")
    clean.crop(crop_box).save(OUT / "03_floor_clean_before_crop.png")
    stats = {name: mask_stats(name) for name in (
        "base", "floor_damaged", "floor_clean", "walls_damaged", "walls_repaired", "boxes",
        "decor/rug_sage", "decor/rug_terracotta", "decor/rug_craft",
    )}
    damaged = np.asarray(load("floor_damaged"))[:, :, 3]
    cleaned = np.asarray(load("floor_clean"))[:, :, 3]
    stats["mask_difference"] = {
        "any_alpha": int(np.count_nonzero((damaged > 0) != (cleaned > 0))),
        "alpha_gt_8": int(np.count_nonzero((damaged > 8) != (cleaned > 8))),
        "alpha_gt_128": int(np.count_nonzero((damaged > 128) != (cleaned > 128))),
    }
    (OUT / "before_geometry.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print(json.dumps(stats, indent=2))


def perspective_coeffs(output_points, input_points):
    matrix = []
    values = []
    for (x, y), (u, v) in zip(output_points, input_points):
        matrix.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        matrix.append([0, 0, 0, x, y, 1, -v * x, -v * y])
        values.extend([u, v])
    return np.linalg.solve(np.asarray(matrix, dtype=np.float64), np.asarray(values, dtype=np.float64))


def warp(image, output_points, input_points):
    coeffs = perspective_coeffs(output_points, input_points)
    return image.transform(SIZE, Image.Transform.PERSPECTIVE, coeffs, Image.Resampling.BICUBIC)


def repair_candidate():
    clean = Image.open(OUT / "before_assets" / "floor_clean.png").convert("RGBA")
    damaged = Image.open(OUT / "before_assets" / "floor_damaged.png").convert("RGBA")
    clean_points = [(742, 846), (1223, 1008), (720, 1300), (217, 1008)]
    damaged_points = [(740, 734), (1239, 908), (720, 1191), (220, 908)]
    source_clean = warp(clean, damaged_points, clean_points)
    source_blur = source_clean.filter(ImageFilter.GaussianBlur(24))
    damaged_blur = damaged.filter(ImageFilter.GaussianBlur(24))
    source_rgb = np.asarray(source_blur, dtype=np.float32)[:, :, :3]
    damaged_rgb = np.asarray(damaged_blur, dtype=np.float32)[:, :, :3]
    ratio = np.clip((damaged_rgb + 4.0) / (source_rgb + 4.0), 0.68, 1.03)
    ratio_image = Image.fromarray(np.uint8(np.clip(ratio * 255.0, 0, 255)), "RGB")
    ratio_target = np.asarray(warp(ratio_image, clean_points, damaged_points), dtype=np.float32) / 255.0
    clean_rgb = np.asarray(clean, dtype=np.float32)[:, :, :3]
    result = clean_rgb * ratio_target * np.asarray([0.985, 0.975, 0.965], dtype=np.float32)

    source_detail = np.asarray(damaged.filter(ImageFilter.GaussianBlur(3)), dtype=np.float32)[:, :, :3] \
        - np.asarray(damaged, dtype=np.float32)[:, :, :3]
    wear = np.clip((source_detail - 7.0) / 45.0, 0.0, 1.0)
    wear_image = Image.fromarray(np.uint8(wear * 255.0), "RGB")
    wear_target = np.asarray(warp(wear_image, clean_points, damaged_points), dtype=np.float32) / 255.0
    result *= 1.0 - wear_target * 0.16

    alpha = np.asarray(clean)[:, :, 3]
    rgba = np.dstack((np.uint8(np.clip(result, 0, 255)), alpha))
    output = Image.fromarray(rgba, "RGBA")
    output.save(OUT / "candidate_floor_damaged.png")
    candidate_base = compose(["base"])
    candidate_base.alpha_composite(output)
    candidate_base.alpha_composite(load("walls_damaged"))
    candidate_base.alpha_composite(load("window_damaged"))
    candidate_base.alpha_composite(load("boxes"))
    candidate_base.save(OUT / "candidate_canvas_damaged.png")
    candidate_base.crop((160, 760, 1280, 1330)).save(OUT / "candidate_floor_damaged_crop.png")
    print("candidate mean RGB", result[alpha > 250].mean(axis=0))


def capture_after():
    initial = compose(["base", "floor_damaged", "walls_damaged", "window_damaged", "boxes"])
    clean = compose(["base", "floor_clean", "walls_damaged", "window_damaged"])
    initial.save(OUT / "12_canvas_damaged_after.png")
    clean.save(OUT / "13_canvas_clean_after.png")
    crop_box = (160, 760, 1280, 1330)
    initial.crop(crop_box).save(OUT / "14_floor_damaged_after_crop.png")
    clean.crop(crop_box).save(OUT / "15_floor_clean_after_crop.png")

    damaged = np.asarray(load("floor_damaged"))
    cleaned = np.asarray(load("floor_clean"))
    damaged_mask = damaged[:, :, 3] > 0
    clean_mask = cleaned[:, :, 3] > 0
    overlay = np.zeros((1440, 1440, 3), dtype=np.uint8)
    overlay[:] = (24, 24, 24)
    overlay[damaged_mask & clean_mask] = (70, 70, 70)
    overlay[damaged_mask & ~clean_mask] = (255, 64, 64)
    overlay[clean_mask & ~damaged_mask] = (0, 220, 255)
    damaged_edge = damaged_mask & (np.asarray(load("floor_damaged").getchannel("A").filter(ImageFilter.MinFilter(5))) == 0)
    clean_edge = clean_mask & (np.asarray(load("floor_clean").getchannel("A").filter(ImageFilter.MinFilter(5))) == 0)
    yy, xx = np.indices((1440, 1440))
    overlay[damaged_edge & ((xx + yy) % 16 < 8)] = (255, 64, 64)
    overlay[clean_edge & ((xx + yy) % 16 >= 8)] = (0, 220, 255)
    Image.fromarray(overlay, "RGB").save(OUT / "16_floor_contours_overlay.png")
    Image.fromarray(overlay, "RGB").crop(crop_box).save(OUT / "17_floor_contours_overlay_crop.png")

    stats = {name: mask_stats(name) for name in ("base", "floor_damaged", "floor_clean")}
    stats["mask_difference"] = {
        "any_alpha": int(np.count_nonzero(damaged_mask != clean_mask)),
        "exact_alpha_bytes": int(np.count_nonzero(damaged[:, :, 3] != cleaned[:, :, 3])),
    }
    stats["control_points"] = {}
    for label, points in {
        "inside": [(742, 870), (500, 940), (980, 940), (260, 1008), (1180, 1008),
                   (720, 1050), (400, 1130), (900, 1130), (530, 1110), (680, 1180),
                   (600, 1200), (720, 1275)],
        "outside": [(720, 800), (720, 830), (180, 1008), (1260, 1008),
                    (250, 1210), (1190, 1210), (720, 1320), (100, 1300)],
    }.items():
        stats["control_points"][label] = [{
            "point": list(point),
            "damaged_alpha": int(damaged[point[1], point[0], 3]),
            "clean_alpha": int(cleaned[point[1], point[0], 3]),
        } for point in points]
    (OUT / "after_geometry.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print(json.dumps(stats["mask_difference"], indent=2))


if __name__ == "__main__":
    if sys.argv[1:] == ["before"]:
        capture_before()
    elif sys.argv[1:] == ["candidate"]:
        repair_candidate()
    elif sys.argv[1:] == ["apply"]:
        repair_candidate()
        shutil.copyfile(OUT / "candidate_floor_damaged.png", ROOM / "floor_damaged.png")
    elif sys.argv[1:] == ["after"]:
        capture_after()
    else:
        raise SystemExit("usage: python tools/floor_geometry_work8.py before|candidate|apply|after")
