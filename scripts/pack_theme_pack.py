#!/usr/bin/env python3
"""HakimiVocab .hktpack Theme Pack Bundler (v0.7.0).

Reads a theme directory containing `theme.json` and local image/media assets,
validates required fields (`id`, `name`), collects relative assets referenced
by `theme.json` as well as images inside `assets/`, and bundles everything into
a GZip-compressed UTF-8 JSON `.hktpack` archive (`hakimi_theme_pack_v1`)
compatible with `ThemePackManager`.

Example:
    python scripts/pack_theme_pack.py \\
      --input ./scripts/raw_data/themes/mambo_summer \\
      --output ./mambo_summer.hktpack
"""

import argparse
import base64
import gzip
import hashlib
import json
from pathlib import Path

PACK_FORMAT_V1 = "hakimi_theme_pack_v1"
THEME_JSON_FILENAME = "theme.json"
BUILTIN_THEME_IDS = {"gemini_starry", "obsidian_amber"}
ALLOWED_ID_START = set("abcdefghijklmnopqrstuvwxyz0123456789")
ALLOWED_ID_CHARS = set("abcdefghijklmnopqrstuvwxyz0123456789_-")

IMAGE_EXTENSIONS = {
    ".png",
    ".webp",
    ".jpg",
    ".jpeg",
    ".gif",
    ".bmp",
    ".avif",
    ".svg",
}
MEDIA_EXTENSIONS = IMAGE_EXTENSIONS | {
    ".mp3",
    ".wav",
    ".ogg",
    ".m4a",
}
BUILTIN_BUNDLE_PREFIXES = ("assets/images/", "assets/audio/")


def format_size(num_bytes: int) -> str:
    """Formats a byte count into a human-readable unit string."""
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024 * 1024:
        return f"{num_bytes / 1024:.1f} KB"
    return f"{num_bytes / (1024 * 1024):.2f} MB"


def is_valid_pack_id(pack_id: str) -> bool:
    """Checks `^[a-z0-9][a-z0-9_-]{0,63}$` matching `ThemePackManager`."""
    if not (1 <= len(pack_id) <= 64):
        return False
    if pack_id[0] not in ALLOWED_ID_START:
        return False
    return all(ch in ALLOWED_ID_CHARS for ch in pack_id)


def normalize_relative_asset_path(raw_value: str) -> str | None:
    """Sanitizes a candidate relative path into POSIX format, or returns None."""
    text = raw_value.strip().replace("\\", "/")
    if not text or text.startswith("/") or ":" in text:
        return None

    segments: list[str] = []
    for part in text.split("/"):
        cleaned = part.strip()
        if not cleaned or cleaned == ".":
            continue
        if cleaned == "..":
            return None
        segments.append(cleaned)

    if not segments:
        return None
    if len(segments) == 1 and segments[0].lower() == THEME_JSON_FILENAME:
        return None
    return "/".join(segments)


def iter_json_strings(node: object) -> list[str]:
    """Recursively extracts all string values from a decoded JSON object."""
    results: list[str] = []
    if isinstance(node, str):
        results.append(node)
    elif isinstance(node, dict):
        for value in node.values():
            results.extend(iter_json_strings(value))
    elif isinstance(node, list):
        for item in node:
            results.extend(iter_json_strings(item))
    return results


def is_within_directory(base_dir: Path, target_path: Path) -> bool:
    """Returns True when `target_path` resolves strictly inside `base_dir`."""
    try:
        target_path.resolve().relative_to(base_dir.resolve())
        return True
    except ValueError:
        return False


def collect_theme_assets(input_dir: Path, theme_data: dict[str, object]) -> dict[str, Path]:
    """Collects relative assets referenced in `theme.json` and under `assets/`."""
    discovered: dict[str, Path] = {}
    resolved_root = input_dir.resolve()

    # 1. Inspect relative file references declared anywhere in theme.json.
    for raw_str in iter_json_strings(theme_data):
        rel_posix = normalize_relative_asset_path(raw_str)
        if rel_posix is None:
            continue

        candidate = (resolved_root / rel_posix).resolve()
        if not is_within_directory(resolved_root, candidate):
            raise ValueError(f"Asset path escapes input directory: {raw_str}")

        if candidate.is_file():
            canonical_rel = candidate.relative_to(resolved_root).as_posix()
            if canonical_rel.lower() != THEME_JSON_FILENAME:
                discovered[canonical_rel] = candidate
            continue

        suffix = Path(rel_posix).suffix.lower()
        if suffix in MEDIA_EXTENSIONS and not rel_posix.startswith(BUILTIN_BUNDLE_PREFIXES):
            raise FileNotFoundError(
                f"Referenced asset in theme.json not found on disk: {rel_posix}"
            )

    # 2. Automatically scan `<input_dir>/assets/` for image files.
    assets_dir = resolved_root / "assets"
    if assets_dir.is_dir():
        for file_path in sorted(assets_dir.rglob("*"), key=lambda p: p.as_posix().lower()):
            if not file_path.is_file():
                continue
            if any(part.startswith(".") for part in file_path.relative_to(resolved_root).parts):
                continue
            if file_path.suffix.lower() not in IMAGE_EXTENSIONS:
                continue
            if not is_within_directory(resolved_root, file_path):
                continue
            canonical_rel = file_path.resolve().relative_to(resolved_root).as_posix()
            discovered.setdefault(canonical_rel, file_path.resolve())

    return dict(sorted(discovered.items(), key=lambda item: item[0]))


def pick_first_str(data: dict[str, object], keys: tuple[str, ...], default: str) -> str:
    """Picks the first non-empty string among `keys` from `data`."""
    for key in keys:
        val = data.get(key)
        if isinstance(val, str) and val.strip():
            return val.strip()
    return default


def build_catalog_entry_template(
    theme_data: dict[str, object],
    pack_id: str,
    name: str,
    output_filename: str,
    size_bytes: int,
    sha256_hex: str,
) -> dict[str, object]:
    """Builds a ready-to-paste JSON entry for `themes_catalog.json`."""
    series = pick_first_str(theme_data, ("series",), "哈基米")
    subtitle = pick_first_str(theme_data, ("subtitle",), "")
    description = pick_first_str(theme_data, ("description",), subtitle)
    pack_version = pick_first_str(
        theme_data,
        ("pack_version", "packVersion", "version"),
        "1.0.0",
    )
    min_app_version = pick_first_str(
        theme_data,
        ("min_app_version", "minAppVersion"),
        "0.7.0",
    )

    entry: dict[str, object] = {
        "id": pack_id,
        "name": name,
        "series": series,
        "subtitle": subtitle,
        "description": description,
        "pack_version": pack_version,
        "min_app_version": min_app_version,
        "size_bytes": size_bytes,
        "sha256": sha256_hex,
        "preview_url": (
            f"https://raw.githubusercontent.com/<owner>/<repo>/main/themes/{pack_id}/preview.webp"
        ),
        "download_url": (
            f"https://github.com/<owner>/<repo>/releases/download/themes-v1/{output_filename}"
        ),
    }

    raw_preview_colors = theme_data.get("preview_colors") or theme_data.get("previewColors")
    if isinstance(raw_preview_colors, list) and raw_preview_colors:
        entry["preview_colors"] = raw_preview_colors

    return entry


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Bundle a HakimiVocab theme folder (theme.json + assets) into a .hktpack file."
    )
    parser.add_argument(
        "--input",
        "-i",
        required=True,
        help="Input theme directory containing theme.json and relative image assets.",
    )
    parser.add_argument(
        "--output",
        "-o",
        required=True,
        help="Output .hktpack file path.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    input_dir = Path(args.input).expanduser().resolve()
    if not input_dir.exists() or not input_dir.is_dir():
        print(f"[error] Input directory not found: {input_dir}")
        return 1

    theme_json_path = input_dir / THEME_JSON_FILENAME
    if not theme_json_path.is_file():
        print(f"[error] Missing required {THEME_JSON_FILENAME} in: {input_dir}")
        return 1

    try:
        raw_theme_text = theme_json_path.read_text(encoding="utf-8")
        decoded_theme = json.loads(raw_theme_text)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        print(f"[error] Failed to parse {theme_json_path}: {exc}")
        return 1

    if not isinstance(decoded_theme, dict):
        print(f"[error] {THEME_JSON_FILENAME} root must be a JSON object.")
        return 1

    raw_id = decoded_theme.get("id")
    raw_name = decoded_theme.get("name")
    if not isinstance(raw_id, str) or not raw_id.strip():
        print(f"[error] {THEME_JSON_FILENAME} is missing required non-empty 'id' field.")
        return 1
    if not isinstance(raw_name, str) or not raw_name.strip():
        print(f"[error] {THEME_JSON_FILENAME} is missing required non-empty 'name' field.")
        return 1

    pack_id = raw_id.strip().lower()
    name = raw_name.strip()
    if not is_valid_pack_id(pack_id):
        print(
            f"[error] Invalid theme 'id' ('{raw_id}'): must match ^[a-z0-9][a-z0-9_-]{{0,63}}$."
        )
        return 1
    if pack_id in BUILTIN_THEME_IDS:
        print(f"[error] Theme 'id' ('{pack_id}') conflicts with a built-in theme.")
        return 1

    theme_data: dict[str, object] = dict(decoded_theme)
    theme_data["id"] = pack_id
    theme_data["name"] = name

    output_path = Path(args.output).expanduser().resolve()
    if output_path.exists() and output_path.is_dir():
        output_path = output_path / f"{pack_id}.hktpack"
    elif output_path.suffix.lower() != ".hktpack":
        output_path = output_path.with_suffix(".hktpack")

    try:
        asset_files = collect_theme_assets(input_dir, theme_data)
    except (ValueError, FileNotFoundError) as exc:
        print(f"[error] {exc}")
        return 1

    print(f"Packing theme pack '{name}' (id: {pack_id}) from {input_dir} ...")
    encoded_assets: dict[str, str] = {}
    total_raw_asset_bytes = 0

    for rel_posix, file_path in asset_files.items():
        raw_bytes = file_path.read_bytes()
        total_raw_asset_bytes += len(raw_bytes)
        encoded_assets[rel_posix] = base64.b64encode(raw_bytes).decode("ascii")
        print(f"  [ok] {rel_posix} ({format_size(len(raw_bytes))})")

    payload: dict[str, object] = {
        "format": PACK_FORMAT_V1,
        "theme.json": theme_data,
    }
    if encoded_assets:
        payload["assets"] = encoded_assets

    json_bytes = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode(
        "utf-8"
    )
    compressed = gzip.compress(json_bytes, compresslevel=9)
    size_bytes = len(compressed)
    sha256_hex = hashlib.sha256(compressed).hexdigest()

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(compressed)

    catalog_entry = build_catalog_entry_template(
        theme_data=theme_data,
        pack_id=pack_id,
        name=name,
        output_filename=output_path.name,
        size_bytes=size_bytes,
        sha256_hex=sha256_hex,
    )

    print("-" * 64)
    print(f"Output     : {output_path}")
    print(
        f"Assets     : {len(encoded_assets)} files (raw total: {format_size(total_raw_asset_bytes)})"
    )
    print(f"size_bytes : {size_bytes} ({format_size(size_bytes)})")
    print(f"sha256     : {sha256_hex}")
    print("-" * 64)
    print("themes_catalog.json entry template:")
    print(json.dumps(catalog_entry, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
