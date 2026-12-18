#!/usr/bin/env python3
"""
Generate HakimiVocab Android launcher icons (adaptive + legacy) and preview.

Features:
- Automatically detects source image in `assets/images/` (including accidental
  double extension like `app_icon_source.jpg.jpg`) and moves it to
  `scripts/raw_data/app_icon_source.jpg` so raw source images are never bundled
  into the APK.
- Removes disconnected stray marks in the upper-right corner without touching
  cat ears or hair accessories.
- Performs exterior connected-component white background removal with soft
  anti-aliased alpha matting and color decontamination (zero white halo on dark
  backgrounds) while preserving 100% of inner linework, face, and white inner
  cat ears.
- Generates deep-space dark purple radial gradient background (#2E1F54 -> #110C22)
  with delicate subtle starlight specks.
- Outputs Android adaptive icon XML + foreground/background layers across all 5
  mipmap densities, legacy `ic_launcher.png` across all 5 mipmap densities, and
  a 512x512 preview at `%TEMP%/hakimi_icon_preview.png`.
"""

from __future__ import annotations

import os
import shutil
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage


REPO_ROOT = Path(__file__).resolve().parent.parent
ASSETS_IMAGES_DIR = REPO_ROOT / "assets" / "images"
RAW_DATA_DIR = REPO_ROOT / "scripts" / "raw_data"
RAW_SOURCE_PATH = RAW_DATA_DIR / "app_icon_source.jpg"
ANDROID_RES_DIR = REPO_ROOT / "android" / "app" / "src" / "main" / "res"

ADAPTIVE_SIZES = {
    "mipmap-mdpi": 108,
    "mipmap-hdpi": 162,
    "mipmap-xhdpi": 216,
    "mipmap-xxhdpi": 324,
    "mipmap-xxxhdpi": 432,
}

LEGACY_SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""


def locate_and_prepare_source() -> Path:
    """Locate source icon image and move it out of assets/images if needed."""
    RAW_DATA_DIR.mkdir(parents=True, exist_ok=True)

    candidates = [
        ASSETS_IMAGES_DIR / "app_icon_source.jpg",
        ASSETS_IMAGES_DIR / "app_icon_source.jpg.jpg",
        ASSETS_IMAGES_DIR / "app_icon_source.jpeg",
        ASSETS_IMAGES_DIR / "app_icon_source.png",
    ]
    for candidate in candidates:
        if candidate.exists():
            print(f"[source] Moving {candidate.relative_to(REPO_ROOT)} -> {RAW_SOURCE_PATH.relative_to(REPO_ROOT)}")
            if RAW_SOURCE_PATH.exists():
                RAW_SOURCE_PATH.unlink()
            shutil.move(str(candidate), str(RAW_SOURCE_PATH))
            return RAW_SOURCE_PATH

    if RAW_SOURCE_PATH.exists():
        print(f"[source] Using existing {RAW_SOURCE_PATH.relative_to(REPO_ROOT)}")
        return RAW_SOURCE_PATH

    raise FileNotFoundError(
        "Could not find app_icon_source.jpg in assets/images/ or scripts/raw_data/."
    )


def remove_stray_marks_and_cutout(src_img: Image.Image) -> Image.Image:
    """
    Remove upper-right stray marks and perform zero-white-halo cutout with
    color decontamination.
    """
    rgb = np.array(src_img.convert("RGB"), dtype=np.float32)
    h, w, _ = rgb.shape

    # 1. Remove disconnected stray strokes (such as upper-right stray lines)
    #    by keeping only the dominant foreground component.
    non_white = (rgb[:, :, 0] < 240) | (rgb[:, :, 1] < 240) | (rgb[:, :, 2] < 240)
    fg_labels, fg_num = ndimage.label(non_white)
    if fg_num > 1:
        comp_sizes = ndimage.sum(non_white, fg_labels, range(1, fg_num + 1))
        main_id = int(np.argmax(comp_sizes)) + 1
        stray_mask = (fg_labels > 0) & (fg_labels != main_id)
        # Dilate stray mask slightly to also wipe JPEG ringing halos around stray strokes
        stray_mask_dilated = ndimage.binary_dilation(stray_mask, iterations=4)
        # Protect the main character strictly
        main_mask = fg_labels == main_id
        erase_mask = stray_mask_dilated & (~main_mask)
        rgb[erase_mask] = 255.0
        print(f"[clean] Removed {fg_num - 1} disconnected stray components ({int(stray_mask.sum())} px)")

    # 2. Identify exterior white background connected to image borders,
    #    plus pure-white enclosed exterior hair gap at bottom-left if present.
    is_white_core = (rgb[:, :, 0] >= 242) & (rgb[:, :, 1] >= 242) & (rgb[:, :, 2] >= 242)
    w_labels, w_num = ndimage.label(is_white_core)

    border_ids = set()
    border_ids.update(np.unique(w_labels[0, :]).tolist())
    border_ids.update(np.unique(w_labels[-1, :]).tolist())
    border_ids.update(np.unique(w_labels[:, 0]).tolist())
    border_ids.update(np.unique(w_labels[:, -1]).tolist())
    border_ids.discard(0)

    bg_seed = np.isin(w_labels, list(border_ids))

    # Also check for enclosed pure-white background gaps strictly between outer hair
    # strands in the bottom-left corner (far from inner ears and face)
    for comp_id in range(1, w_num + 1):
        if comp_id in border_ids:
            continue
        ys, xs = np.where(w_labels == comp_id)
        if len(ys) < 300:
            continue
        # Bottom-left hair gap region (below left ear, left of face/chin)
        if xs.max() < int(w * 0.14) and ys.min() > int(h * 0.78):
            patch = rgb[ys, xs]
            # Confirm it is neutral pure white, not warm face skin
            if patch.mean() >= 246.0 and (patch[:, 0].mean() - patch[:, 2].mean()) < 4.0:
                bg_seed[ys, xs] = True
                print(f"[clean] Included bottom-left hair gap ({len(ys)} px) in background")

    # 3. Distance-based transition band and nearest confident foreground color propagation
    #    Confident foreground: >= 3.2 px away from white background seed.
    dist_to_bg = ndimage.distance_transform_edt(~bg_seed)
    confident_fg = dist_to_bg >= 3.2

    # Nearest confident foreground pixel for every pixel in the image
    _, nearest_idx = ndimage.distance_transform_edt(~confident_fg, return_indices=True)
    fg_color = rgb[nearest_idx[0], nearest_idx[1]]

    # 4. Compute matte alpha in the narrow edge band (0 < dist_to_bg < 3.2)
    #    Using linear projection between white W=(255,255,255) and true foreground F:
    #    C = alpha * F + (1 - alpha) * W  =>  alpha = ((W - C) . (W - F)) / ||W - F||^2
    W = np.array([255.0, 255.0, 255.0], dtype=np.float32)
    diff_wf = W - fg_color
    diff_wc = W - rgb
    denom = np.sum(diff_wf * diff_wf, axis=2)
    dot = np.sum(diff_wc * diff_wf, axis=2)

    alpha_est = np.where(denom > 25.0, dot / np.maximum(denom, 1e-5), 1.0)
    alpha_est = np.clip(alpha_est, 0.0, 1.0)

    # Tighten alpha slightly at very low values to remove faint JPEG white fringe
    alpha_clean = np.clip((alpha_est - 0.08) / 0.84, 0.0, 1.0)
    # Slight smooth S-curve on edge alpha for crisp yet anti-aliased outlines
    alpha_clean = alpha_clean * alpha_clean * (3.0 - 2.0 * alpha_clean)

    alpha = np.ones((h, w), dtype=np.float32)
    alpha[bg_seed] = 0.0
    transition = (~bg_seed) & (~confident_fg)
    alpha[transition] = alpha_clean[transition]

    # Also check 1px dilation into bg_seed where outline AA slightly bled above 242
    # Keep bg_seed strictly 0.0 so outer white stays completely transparent.
    # Gently smooth alpha ONLY inside the narrow transition rim to avoid jaggedness
    alpha_blurred = ndimage.gaussian_filter(alpha, sigma=0.45)
    rim_smooth = (dist_to_bg > 0.0) & (dist_to_bg < 2.6)
    alpha[rim_smooth] = np.minimum(alpha[rim_smooth], alpha_blurred[rim_smooth])
    alpha[bg_seed] = 0.0
    alpha[confident_fg] = 1.0

    # 5. Color decontamination (去白边):
    #    In the edge transition band, replace white-contaminated RGB with true
    #    propagated foreground color `fg_color` so compositing over dark purple
    #    produces ZERO white halo!
    decontam_weight = np.clip((1.0 - alpha) * 1.6, 0.0, 1.0)
    # Also partially decontaminate transition pixels even with higher alpha (0.7~0.99)
    edge_band = (dist_to_bg > 0.0) & (dist_to_bg < 2.5)
    decontam_weight = np.where(edge_band, np.maximum(decontam_weight, 0.85 * (1.0 - dist_to_bg / 2.5)), 0.0)
    decontam_weight = np.where(bg_seed, 1.0, decontam_weight)
    decontam_weight = np.where(confident_fg, 0.0, decontam_weight)

    out_rgb = rgb * (1.0 - decontam_weight[:, :, None]) + fg_color * decontam_weight[:, :, None]
    out_rgb = np.clip(out_rgb, 0, 255).astype(np.uint8)
    out_a = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)

    rgba = np.dstack([out_rgb, out_a])
    return Image.fromarray(rgba, mode="RGBA")


def build_deep_space_background(size: int) -> Image.Image:
    """
    Create deep-space dark purple radial gradient background:
    center glow #2E1F54 -> outer deep night sky #110C22,
    with delicate subtle starlight specks.
    """
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float64)
    nx = xx / float(size - 1)
    ny = yy / float(size - 1)

    # Center glow slightly above vertical center to halo behind Hakimi's head/ears
    cx, cy = 0.50, 0.44
    dist = np.sqrt((nx - cx) ** 2 + (ny - cy) ** 2)
    t = np.clip(dist / 0.62, 0.0, 1.0)
    # Smoothstep falloff for soft nebula-like radial glow
    falloff = t * t * (3.0 - 2.0 * t)

    center_col = np.array([0x2E, 0x1F, 0x54], dtype=np.float64)  # #2E1F54
    outer_col = np.array([0x11, 0x0C, 0x22], dtype=np.float64)   # #110C22

    bg = center_col[None, None, :] * (1.0 - falloff[:, :, None]) + outer_col[None, None, :] * falloff[:, :, None]

    # Subtle blue-noise-like deterministic micro-dither to prevent 8-bit gradient banding
    rng = np.random.default_rng(42043)
    dither = rng.uniform(-0.45, 0.45, size=bg.shape)
    bg_u8 = np.clip(bg + dither, 0, 255).astype(np.uint8)

    img = Image.fromarray(bg_u8, mode="RGB").convert("RGBA")

    # Add a few delicate, low-key starlight specks in the upper/outer deep space
    # Coordinates normalized in [0, 1] relative to the 108dp canvas, focused inside
    # the visible 72dp window (0.167..0.833) above the character silhouette.
    star_layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(star_layer)

    # (nx, ny, radius_rel, color_rgba, is_sparkle)
    stars = [
        (0.26, 0.25, 0.0026, (238, 228, 255, 195), True),   # delicate upper-left 4-point star
        (0.75, 0.24, 0.0024, (253, 242, 206, 185), True),   # delicate upper-right warm star
        (0.35, 0.21, 0.0020, (216, 202, 255, 145), False),
        (0.62, 0.20, 0.0019, (226, 215, 255, 130), False),
        (0.21, 0.34, 0.0018, (205, 190, 255, 120), False),
        (0.79, 0.31, 0.0019, (220, 208, 255, 135), False),
        (0.41, 0.27, 0.0014, (240, 232, 255, 105), False),
        (0.69, 0.28, 0.0015, (245, 235, 215, 110), False),
        (0.30, 0.31, 0.0013, (200, 188, 245, 95), False),
        (0.55, 0.22, 0.0014, (218, 204, 255, 100), False),
    ]

    glow_layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow_layer)

    for sx, sy, sr, col, is_sparkle in stars:
        px = sx * size
        py = sy * size
        r = max(1.0, sr * size)
        # Soft outer halo on separate blurred layer
        glow_col = (col[0], col[1], col[2], int(col[3] * 0.32))
        gr = r * (3.4 if is_sparkle else 2.4)
        glow_draw.ellipse((px - gr, py - gr, px + gr, py + gr), fill=glow_col)

        if is_sparkle:
            # Crisp slender 4-point star polygon
            arm = r * 4.2
            waist = r * 0.65
            pts = [
                (px, py - arm),
                (px + waist, py - waist),
                (px + arm, py),
                (px + waist, py + waist),
                (px, py + arm),
                (px - waist, py + waist),
                (px - arm, py),
                (px - waist, py - waist),
            ]
            draw.polygon(pts, fill=col)
            core_r = r * 0.85
            draw.ellipse((px - core_r, py - core_r, px + core_r, py + core_r), fill=(255, 252, 255, min(255, col[3] + 35)))
        else:
            draw.ellipse((px - r, py - r, px + r, py + r), fill=col)

    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(radius=max(1.2, size / 240.0)))
    star_layer = star_layer.filter(ImageFilter.GaussianBlur(radius=max(0.3, size / 1400.0)))
    img = Image.alpha_composite(img, glow_layer)
    img = Image.alpha_composite(img, star_layer)
    return img.convert("RGB")


def compose_adaptive_foreground(cutout: Image.Image, canvas_size: int) -> Image.Image:
    """
    Place Hakimi cutout onto transparent 108dp adaptive foreground canvas.
    Scaled to ~68% of the 108dp canvas and shifted slightly downward so:
    - Ahoge and both cat ears sit comfortably inside the circular/squircle safe zone.
    - Bottom/left/right hair edges extend cleanly just beyond the 72dp viewport mask
      so no flat cut-off border floats inside the launcher icon.
    """
    fg_canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))

    scale = 0.68
    target_w = int(round(canvas_size * scale))
    target_h = int(round(canvas_size * scale))
    resized = cutout.resize((target_w, target_h), Image.Resampling.LANCZOS)

    x0 = int(round((canvas_size - target_w) / 2.0))
    # Centered slightly downward: extra headroom above ahoge & cat ears for circular masks
    y0 = int(round(canvas_size * 0.190))

    fg_canvas.paste(resized, (x0, y0), resized)
    return fg_canvas


def generate_all_icons() -> Path:
    src_path = locate_and_prepare_source()
    src_img = Image.open(src_path)
    cutout = remove_stray_marks_and_cutout(src_img)

    # Render master adaptive layers at high resolution (1024x1024) then downsample cleanly
    master_size = 1024
    master_bg = build_deep_space_background(master_size)
    master_fg = compose_adaptive_foreground(cutout, master_size)

    # 1. Write adaptive icon XML
    anydpi_dir = ANDROID_RES_DIR / "mipmap-anydpi-v26"
    anydpi_dir.mkdir(parents=True, exist_ok=True)
    xml_path = anydpi_dir / "ic_launcher.xml"
    xml_path.write_text(ADAPTIVE_XML, encoding="utf-8", newline="\n")
    print(f"[write] {xml_path.relative_to(REPO_ROOT)}")

    # 2. Write adaptive foreground + background layers for all 5 densities
    for folder, px in ADAPTIVE_SIZES.items():
        out_dir = ANDROID_RES_DIR / folder
        out_dir.mkdir(parents=True, exist_ok=True)

        bg_resized = master_bg.resize((px, px), Image.Resampling.LANCZOS)
        fg_resized = master_fg.resize((px, px), Image.Resampling.LANCZOS)

        bg_path = out_dir / "ic_launcher_background.png"
        fg_path = out_dir / "ic_launcher_foreground.png"
        bg_resized.save(bg_path, format="PNG", optimize=True)
        fg_resized.save(fg_path, format="PNG", optimize=True)
        print(f"[write] {folder}/ic_launcher_{{background,foreground}}.png ({px}x{px})")

    # 3. Compose full-icon master from the visible 72dp viewport (center 66.67% of 108dp)
    #    This matches exactly what Android displays on home screens and avoids any
    #    floating cropped edges while keeping generous dark-purple headroom above ears/ahoge.
    master_composite = Image.alpha_composite(master_bg.convert("RGBA"), master_fg).convert("RGB")
    crop_margin = int(round(master_size * (18.0 / 108.0)))
    legacy_master = master_composite.crop(
        (crop_margin, crop_margin, master_size - crop_margin, master_size - crop_margin)
    )

    # 4. Write legacy ic_launcher.png for all 5 densities
    for folder, px in LEGACY_SIZES.items():
        out_dir = ANDROID_RES_DIR / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        legacy_resized = legacy_master.resize((px, px), Image.Resampling.LANCZOS)
        legacy_path = out_dir / "ic_launcher.png"
        legacy_resized.save(legacy_path, format="PNG", optimize=True)
        print(f"[write] {folder}/ic_launcher.png ({px}x{px})")

    # 5. Write 512x512 preview to %TEMP%\hakimi_icon_preview.png
    preview_path = Path(tempfile.gettempdir()) / "hakimi_icon_preview.png"
    preview_img = legacy_master.resize((512, 512), Image.Resampling.LANCZOS)
    preview_img.save(preview_path, format="PNG", optimize=True)
    print(f"[preview] {preview_path} (512x512)")

    return preview_path


if __name__ == "__main__":
    generate_all_icons()
