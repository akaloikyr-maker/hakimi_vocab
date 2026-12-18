#!/usr/bin/env python3
"""Lossless exterior-connected-component matting & alignment for cat tree assets.

Finds `cat_tree_sleep_raw.*` and `cat_tree_hiss_raw.*` in `scripts/raw_data/` or
`assets/images/` (moving any raw files found in `assets/images/` into
`scripts/raw_data/` so white-background originals are never bundled in the APK).

Performs:
1. Exterior 4-border connected-component background removal (never globally
   deleting white, so the cream plush cushion, white inner ears, eye highlights,
   socks, and clothing highlights stay 100% intact).
2. Targeted removal of genuine enclosed exterior pure-white holes (e.g. hair
   strand loops near the silhouette perimeter) while guarding interior whites.
3. Bottom-right corner isolated watermark/speckle cleanup.
4. Sub-pixel alpha feathering + white-background color decontamination
   (un-premultiplying edge pixels against pure white so dark backgrounds have
   zero white halo).
5. Wooden-base geometric alignment across sleep & hiss frames so switching
   states keeps the cat tree completely stationary.
6. Exports ~512px wide transparent PNGs to `assets/images/cat_tree_sleep.png`
   and `assets/images/cat_tree_hiss.png`, ensures `assets/audio/.gitkeep`, and
   writes a dark-purple side-by-side preview to `%TEMP%/hakimi_cat_preview.png`.
"""

from __future__ import annotations

import os
import shutil
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

PROJECT_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = PROJECT_ROOT / "scripts" / "raw_data"
ASSETS_IMAGES_DIR = PROJECT_ROOT / "assets" / "images"
ASSETS_AUDIO_DIR = PROJECT_ROOT / "assets" / "audio"

TARGET_WIDTH = 512


def find_and_relocate_raw(stem: str) -> Path:
    """Locate `<stem>.*` in `scripts/raw_data/` or `assets/images/`.

    If found inside `assets/images/`, move it to `scripts/raw_data/` so raw
    white-background files are never packaged into the APK.
    """
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    ASSETS_IMAGES_DIR.mkdir(parents=True, exist_ok=True)

    # Check assets/images first so any freshly dropped raw asset is relocated.
    in_assets = sorted(ASSETS_IMAGES_DIR.glob(f"{stem}.*"))
    if in_assets:
        src = in_assets[0]
        dst = RAW_DIR / src.name
        if dst.exists():
            dst.unlink()
        shutil.move(str(src), str(dst))
        print(f"[relocate] Moved raw asset {src.name} -> scripts/raw_data/{dst.name}")
        return dst

    in_raw = sorted(RAW_DIR.glob(f"{stem}.*"))
    if in_raw:
        return in_raw[0]

    raise FileNotFoundError(
        f"Could not find {stem}.* in {ASSETS_IMAGES_DIR} or {RAW_DIR}"
    )


def remove_white_background(im: Image.Image) -> Image.Image:
    """Exterior connected-component matting with edge decontamination."""
    rgb = np.array(im.convert("RGB"), dtype=np.float32)
    h, w = rgb.shape[:2]

    min_c = np.min(rgb, axis=2)
    max_c = np.max(rgb, axis=2)
    chroma = max_c - min_c
    dist_white = np.sqrt(np.sum((255.0 - rgb) ** 2, axis=2))

    # Stage 1: Exterior connected-component flood fill starting from all 4 borders.
    # Background pixels are very close to pure white with very low saturation.
    bg_candidate = (min_c >= 232.0) & (chroma <= 18.0) & (dist_white <= 34.0)
    labeled, _ = ndimage.label(bg_candidate)

    border_labels = set(
        np.unique(
            np.concatenate(
                [labeled[0, :], labeled[-1, :], labeled[:, 0], labeled[:, -1]]
            )
        )
    )
    border_labels.discard(0)
    exterior_bg = np.isin(labeled, list(border_labels))

    # Stage 2: Remove small isolated watermark/speckles in the bottom-right corner
    # (bottom-right 14% x 14% region, not connected to the main subject).
    fg_initial = ~exterior_bg
    fg_lbl, fg_n = ndimage.label(fg_initial)
    if fg_n > 1:
        sizes = ndimage.sum(fg_initial, fg_lbl, range(1, fg_n + 1))
        main_label = int(np.argmax(sizes)) + 1
        br_y0 = int(h * 0.84)
        br_x0 = int(w * 0.84)
        for comp_id in range(1, fg_n + 1):
            if comp_id == main_label:
                continue
            comp_mask = fg_lbl == comp_id
            ys, xs = np.where(comp_mask)
            # Only remove isolated tiny speckles in bottom-right watermark zone
            # (never remove floating stars / zZz / text in the upper/left area).
            if ys.min() >= br_y0 and xs.min() >= br_x0:
                exterior_bg |= comp_mask

    # Stage 3: Targeted enclosed exterior pure-white holes (hair strand loops
    # along the outer silhouette perimeter).
    # We strictly require:
    # - Truly pure neutral white core (min_c >= 246, chroma <= 7)
    # - Located in the outer silhouette hair/rope margin (not inside face/eyes/
    #   cushion/ears/body/angry-mark). Specifically, outside the central head/body
    #   box or right next to exterior_bg (within thin hair stroke distance).
    pure_hole_cand = (min_c >= 244.0) & (chroma <= 8.0) & (~exterior_bg)
    hole_lbl, hole_n = ndimage.label(pure_hole_cand)
    # Distance from exterior background so we only consider pockets near outer hair
    dist_from_ext = ndimage.distance_transform_edt(~exterior_bg)

    for comp_id in range(1, hole_n + 1):
        comp_mask = hole_lbl == comp_id
        area = int(comp_mask.sum())
        if area < 120 or area > 8000:
            continue
        ys, xs = np.where(comp_mask)
        cx = float(xs.mean()) / w
        cy = float(ys.mean()) / h
        px = rgb[ys, xs]
        mean_min = float(np.min(px, axis=1).mean())
        mean_chroma = float((np.max(px, axis=1) - np.min(px, axis=1)).mean())
        min_dist_ext = float(dist_from_ext[ys, xs].min())

        # Must be genuinely pure neutral white (background-like, NOT warm cream
        # cushion or pinkish inner ear or shaded white clothes).
        if mean_min < 248.5 or mean_chroma > 4.2:
            continue

        # Must lie in the outer silhouette hair-loop zones (left edge < 0.27 or
        # right edge > 0.65) and separated from exterior by a thin hair strand.
        in_outer_hair_margin = (cx < 0.27 or cx > 0.65) and (0.25 < cy < 0.56)
        if in_outer_hair_margin and min_dist_ext <= 42.0:
            exterior_bg |= comp_mask

    # Stage 4: Smooth anti-aliased edge alpha + white-halo color decontamination.
    # Identify a narrow transition band (3px inward from exterior_bg) where
    # JPEG anti-aliasing blended the outline with pure white (255, 255, 255).
    alpha = np.where(exterior_bg, 0.0, 1.0).astype(np.float32)

    # Distance inward into the foreground from the exterior background
    inward_dist = ndimage.distance_transform_edt(~exterior_bg)
    edge_band = (inward_dist > 0.0) & (inward_dist <= 3.5)

    # Estimate partial coverage in the 3px anti-alias band from distance to white.
    # Pure outline pixels have dist_white >> 80 (alpha = 1.0); pixels strongly
    # blended with white (dist_white < 75) get smooth fractional alpha.
    edge_alpha = np.clip((dist_white - 10.0) / 68.0, 0.0, 1.0)
    # Taper influence so pixels >= 2.5px inward stay fully opaque unless near-white.
    taper = np.clip((inward_dist - 1.2) / 2.3, 0.0, 1.0)
    blended_alpha = np.maximum(edge_alpha, taper)
    alpha = np.where(edge_band, blended_alpha, alpha)

    # Slight 0.6px Gaussian smoothing on alpha strictly in the edge vicinity
    # to eliminate staircase jaggies without blurring interior features.
    alpha_smooth = ndimage.gaussian_filter(alpha, sigma=0.65)
    near_edge = ndimage.binary_dilation(exterior_bg, iterations=3) & (
        ~ndimage.binary_erosion(exterior_bg, iterations=2)
    )
    alpha = np.where(near_edge, alpha_smooth, alpha)
    alpha = np.where(alpha < 0.03, 0.0, alpha)
    alpha = np.clip(alpha, 0.0, 1.0)

    # White-halo color decontamination (un-premultiply against white background):
    # Observed C = a * C_fg + (1 - a) * 255  =>  C_fg = (C - (1 - a) * 255) / a
    decontam_rgb = rgb.copy()
    semi_mask = (alpha > 0.02) & (alpha < 0.995) & near_edge
    a_safe = np.maximum(alpha[semi_mask, None], 0.18)
    recovered = (
        rgb[semi_mask] - (1.0 - alpha[semi_mask, None]) * 255.0
    ) / a_safe
    # Also gently clamp residual white fringe on very low-alpha pixels using
    # nearest solid foreground color via morphological erosion fallback.
    solid_fg = alpha >= 0.85
    if solid_fg.any():
        _, nearest_idx = ndimage.distance_transform_edt(
            ~solid_fg, return_indices=True
        )
        nearest_rgb = rgb[nearest_idx[0], nearest_idx[1]]
        # Blend un-premultiplied color with nearest solid outline color for
        # very thin fringe pixels (alpha < 0.55) to guarantee zero white ring.
        low_a = alpha[semi_mask, None]
        w_nearest = np.clip((0.55 - low_a) / 0.45, 0.0, 1.0)
        recovered = np.clip(recovered, 0.0, 255.0)
        recovered = recovered * (1.0 - w_nearest) + nearest_rgb[semi_mask] * w_nearest
    decontam_rgb[semi_mask] = np.clip(recovered, 0.0, 255.0)

    # Zero RGB on fully transparent pixels for better PNG compression.
    decontam_rgb[alpha <= 0.0] = 0.0

    rgba = np.dstack([decontam_rgb, alpha * 255.0]).astype(np.uint8)
    return Image.fromarray(rgba, mode="RGBA")


def measure_wooden_base(im: Image.Image) -> tuple[float, float, float]:
    """Measure (center_x, bottom_y, base_width) of the cat tree wooden base."""
    arr = np.array(im)
    h, w = arr.shape[:2]
    alpha = arr[:, :, 3]
    # Bottom 26% contains exclusively the square wooden base of the cat tree.
    y0 = int(h * 0.74)
    sub = alpha[y0:, :] > 128
    ys, xs = np.where(sub)
    if len(ys) == 0:
        raise RuntimeError("Could not detect wooden base in matted image.")
    cx = 0.5 * (float(xs.min()) + float(xs.max()))
    bottom_y = float(y0 + ys.max())
    base_w = float(xs.max() - xs.min())
    return cx, bottom_y, base_w


def align_and_export(
    sleep_im: Image.Image, hiss_im: Image.Image
) -> tuple[Image.Image, Image.Image]:
    """Align hiss to sleep via wooden base coordinates, then crop & resize."""
    s_cx, s_by, s_bw = measure_wooden_base(sleep_im)
    h_cx, h_by, h_bw = measure_wooden_base(hiss_im)
    print(
        f"[align] sleep base: cx={s_cx:.1f}, bottom={s_by:.1f}, w={s_bw:.1f} | "
        f"hiss base: cx={h_cx:.1f}, bottom={h_by:.1f}, w={h_bw:.1f}"
    )

    # Scale hiss so wooden base widths match exactly, then translate so base
    # center_x and bottom_y match sleep's coordinates.
    scale = s_bw / h_bw
    if abs(scale - 1.0) > 1e-4:
        new_w = max(1, int(round(hiss_im.width * scale)))
        new_h = max(1, int(round(hiss_im.height * scale)))
        hiss_scaled = hiss_im.resize((new_w, new_h), Image.Resampling.LANCZOS)
        h_cx *= scale
        h_by *= scale
    else:
        hiss_scaled = hiss_im

    dx = int(round(s_cx - h_cx))
    dy = int(round(s_by - h_by))

    # Place both on a generous shared canvas so neither frame clips.
    pad = 128
    cw = max(sleep_im.width, hiss_scaled.width) + pad * 2
    ch = max(sleep_im.height, hiss_scaled.height) + pad * 2

    canvas_sleep = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    canvas_hiss = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))

    canvas_sleep.paste(sleep_im, (pad, pad))
    canvas_hiss.paste(hiss_scaled, (pad + dx, pad + dy))

    # Compute union non-transparent bounding box across both frames so their
    # cropped canvases have identical dimensions and identical wooden base position.
    a_sleep = np.array(canvas_sleep)[:, :, 3] > 8
    a_hiss = np.array(canvas_hiss)[:, :, 3] > 8
    union = a_sleep | a_hiss
    ys, xs = np.where(union)
    margin = 24
    x0 = max(0, int(xs.min()) - margin)
    y0 = max(0, int(ys.min()) - margin)
    x1 = min(cw, int(xs.max()) + margin + 1)
    y1 = min(ch, int(ys.max()) + margin + 1)

    crop_box = (x0, y0, x1, y1)
    cropped_sleep = canvas_sleep.crop(crop_box)
    cropped_hiss = canvas_hiss.crop(crop_box)

    # Downscale to ~512px width (keeping aspect ratio) with Lanczos resampling.
    out_w = TARGET_WIDTH
    out_h = max(1, int(round(cropped_sleep.height * (out_w / cropped_sleep.width))))

    final_sleep = cropped_sleep.resize((out_w, out_h), Image.Resampling.LANCZOS)
    final_hiss = cropped_hiss.resize((out_w, out_h), Image.Resampling.LANCZOS)
    return final_sleep, final_hiss


def build_preview(sleep_im: Image.Image, hiss_im: Image.Image, out_path: Path) -> None:
    """Create a dark starry-purple side-by-side preview to inspect edge quality."""
    gap = 40
    pad = 48
    w = sleep_im.width * 2 + gap + pad * 2
    h = max(sleep_im.height, hiss_im.height) + pad * 2 + 36

    # Deep starry purple gradient matching HakimiColors.bgDeep -> bgIndigo
    y_grad = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None, None]
    top_rgb = np.array([12, 16, 32], dtype=np.float32)
    bot_rgb = np.array([28, 22, 54], dtype=np.float32)
    bg_arr = (top_rgb * (1.0 - y_grad) + bot_rgb * y_grad).astype(np.uint8)
    bg_arr = np.broadcast_to(bg_arr, (h, w, 3)).copy()
    preview = Image.fromarray(bg_arr, mode="RGB").convert("RGBA")

    draw = ImageDraw.Draw(preview)
    # Subtle baseline guide to visually verify wooden-base alignment.
    guide_y = pad + sleep_im.height - 6
    draw.line([(pad, guide_y), (w - pad, guide_y)], fill=(167, 139, 250, 90), width=1)

    preview.alpha_composite(sleep_im, (pad, pad))
    preview.alpha_composite(hiss_im, (pad + sleep_im.width + gap, pad))

    draw.text((pad + 12, h - 30), "cat_tree_sleep.png", fill=(196, 181, 253, 230))
    draw.text(
        (pad + sleep_im.width + gap + 12, h - 30),
        "cat_tree_hiss.png",
        fill=(253, 230, 138, 230),
    )

    preview.convert("RGB").save(out_path, format="PNG", optimize=True)


def ensure_audio_dir() -> None:
    ASSETS_AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    gitkeep = ASSETS_AUDIO_DIR / ".gitkeep"
    if not gitkeep.exists():
        gitkeep.write_text("", encoding="utf-8")
        print(f"[audio] Created {gitkeep}")


def main() -> None:
    sleep_raw = find_and_relocate_raw("cat_tree_sleep_raw")
    hiss_raw = find_and_relocate_raw("cat_tree_hiss_raw")

    print(f"[load] sleep={sleep_raw}")
    print(f"[load] hiss ={hiss_raw}")

    sleep_matted = remove_white_background(Image.open(sleep_raw))
    hiss_matted = remove_white_background(Image.open(hiss_raw))

    final_sleep, final_hiss = align_and_export(sleep_matted, hiss_matted)

    sleep_out = ASSETS_IMAGES_DIR / "cat_tree_sleep.png"
    hiss_out = ASSETS_IMAGES_DIR / "cat_tree_hiss.png"
    final_sleep.save(sleep_out, format="PNG", optimize=True)
    final_hiss.save(hiss_out, format="PNG", optimize=True)

    print(
        f"[export] {sleep_out} ({final_sleep.size}, {sleep_out.stat().st_size // 1024} KB)"
    )
    print(
        f"[export] {hiss_out} ({final_hiss.size}, {hiss_out.stat().st_size // 1024} KB)"
    )

    preview_path = Path(tempfile.gettempdir()) / "hakimi_cat_preview.png"
    build_preview(final_sleep, final_hiss, preview_path)
    print(f"[preview] {preview_path}")

    ensure_audio_dir()


if __name__ == "__main__":
    main()
