#!/usr/bin/env python3
"""HakimiVocab FFmpeg Voice Pack Polisher & .hkvpack Bundler.

Scans an input folder for dialogue clips named `home_*`, `hiss_*`, or `cheer_*`
(.mp3 / .wav / .m4a / .ogg / .mp4), runs FFmpeg to:
  1. Trim leading & trailing silence (`silenceremove`) for zero-latency playback;
  2. Normalize loudness (`loudnorm`) for consistent volume across clips;
  3. Transcode to lightweight 64kbps mono MP3;
  4. Bundle all processed clips into a single GZip-compressed UTF-8 JSON
     `.hkvpack` file (`hakimi_voice_pack_v1`) ready for direct import in-app.

Example:
    python scripts/pack_voice_pack.py \\
      --input ./raw_voices \\
      --name "傲娇哈基米" \\
      --id hakimi_tsundere \\
      --output ./hakimi_tsundere.hkvpack
"""

from __future__ import annotations

import argparse
import base64
import gzip
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, List, Optional, Tuple

PACK_FORMAT_V1 = "hakimi_voice_pack_v1"
SUPPORTED_EXTENSIONS = (".wav", ".m4a", ".mp3", ".ogg", ".mp4")
EXTENSION_PRIORITY = {ext: idx for idx, ext in enumerate(SUPPORTED_EXTENSIONS)}
VOICE_ID_PATTERN = re.compile(r"^(home|hiss|cheer)_[a-z0-9_]+$")

SILENCE_AND_LOUDNORM_FILTER = (
    "silenceremove=start_periods=1:start_duration=0:start_threshold=-42dB:detection=peak,"
    "areverse,"
    "silenceremove=start_periods=1:start_duration=0:start_threshold=-42dB:detection=peak,"
    "areverse,"
    "loudnorm=I=-16:TP=-1.5:LRA=11"
)
FALLBACK_LOUDNORM_FILTER = "loudnorm=I=-16:TP=-1.5:LRA=11"


def sanitize_pack_id(raw_id: Optional[str], fallback_name: str) -> str:
    """Produces a filesystem-safe lowercase ASCII voice pack ID."""
    candidate = (raw_id or "").strip().lower()
    candidate = re.sub(r"[^a-z0-9_-]+", "_", candidate).strip("_-")
    if candidate and candidate != "default_silent":
        return candidate[:48]

    from_name = re.sub(r"[^a-z0-9_-]+", "_", fallback_name.strip().lower()).strip("_-")
    if from_name and from_name != "default_silent":
        return from_name[:48]

    digest = hashlib.sha1(fallback_name.encode("utf-8")).hexdigest()[:8]
    return f"voice_{digest}"


def discover_voice_files(input_dir: Path) -> List[Tuple[str, Path]]:
    """Finds valid `home_*`, `hiss_*`, and `cheer_*` media files in input_dir."""
    selected: Dict[str, Path] = {}

    for path in sorted(input_dir.iterdir(), key=lambda p: p.name.lower()):
        if not path.is_file():
            continue
        ext = path.suffix.lower()
        if ext not in EXTENSION_PRIORITY:
            continue
        stem = path.stem.strip().lower()
        if not VOICE_ID_PATTERN.match(stem):
            continue

        existing = selected.get(stem)
        if existing is None:
            selected[stem] = path
        else:
            existing_prio = EXTENSION_PRIORITY[existing.suffix.lower()]
            new_prio = EXTENSION_PRIORITY[ext]
            if new_prio < existing_prio:
                print(
                    f"[warn] Duplicate clip for '{stem}': preferring {path.name} over {existing.name}",
                    file=sys.stderr,
                )
                selected[stem] = path
            else:
                print(
                    f"[warn] Duplicate clip for '{stem}': keeping {existing.name}, skipping {path.name}",
                    file=sys.stderr,
                )

    return sorted(selected.items(), key=lambda item: item[0])


def run_ffmpeg_polish(
    ffmpeg_bin: str,
    source_path: Path,
    dest_path: Path,
    audio_filter: str,
) -> subprocess.CompletedProcess[str]:
    """Runs FFmpeg to filter and encode a single clip to 64kbps mono MP3."""
    cmd = [
        ffmpeg_bin,
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-i",
        str(source_path),
        "-vn",
        "-af",
        audio_filter,
        "-ac",
        "1",
        "-ar",
        "44100",
        "-c:a",
        "libmp3lame",
        "-b:a",
        "64k",
        str(dest_path),
    ]
    return subprocess.run(cmd, capture_output=True, text=True, check=False)


def process_clip(ffmpeg_bin: str, voice_id: str, source_path: Path, work_dir: Path) -> bytes:
    """Polishes one clip with silence trimming + loudnorm and returns MP3 bytes."""
    dest_path = work_dir / f"{voice_id}.mp3"
    proc = run_ffmpeg_polish(
        ffmpeg_bin=ffmpeg_bin,
        source_path=source_path,
        dest_path=dest_path,
        audio_filter=SILENCE_AND_LOUDNORM_FILTER,
    )

    if proc.returncode != 0 or not dest_path.exists() or dest_path.stat().st_size < 256:
        # Retry with loudnorm only if aggressive silence removal emptied an ultra-short clip.
        fallback_proc = run_ffmpeg_polish(
            ffmpeg_bin=ffmpeg_bin,
            source_path=source_path,
            dest_path=dest_path,
            audio_filter=FALLBACK_LOUDNORM_FILTER,
        )
        if (
            fallback_proc.returncode != 0
            or not dest_path.exists()
            or dest_path.stat().st_size == 0
        ):
            err_msg = (fallback_proc.stderr or proc.stderr or "unknown ffmpeg error").strip()
            raise RuntimeError(f"FFmpeg failed on {source_path.name}: {err_msg}")
        print(
            f"  [fallback] {voice_id}: silence trim produced empty clip, applied loudnorm only."
        )

    return dest_path.read_bytes()


def format_size(num_bytes: int) -> str:
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024 * 1024:
        return f"{num_bytes / 1024:.1f} KB"
    return f"{num_bytes / (1024 * 1024):.2f} MB"


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Polish raw character voice clips via FFmpeg and bundle into a .hkvpack file."
    )
    parser.add_argument(
        "--input",
        "-i",
        required=True,
        help="Input directory containing home_*, hiss_*, cheer_* audio/video files.",
    )
    parser.add_argument(
        "--name",
        "-n",
        required=True,
        help="Display name for the voice pack shown in HakimiVocab.",
    )
    parser.add_argument(
        "--id",
        default=None,
        help="Optional lowercase ASCII voice pack ID (auto-derived when omitted).",
    )
    parser.add_argument(
        "--subtitle",
        default="",
        help="Optional short subtitle description for the voice pack.",
    )
    parser.add_argument(
        "--output",
        "-o",
        default=None,
        help="Output .hkvpack path (defaults to ./<pack_id>.hkvpack).",
    )
    parser.add_argument(
        "--ffmpeg",
        default="ffmpeg",
        help="Path to the ffmpeg executable (defaults to 'ffmpeg' on PATH).",
    )
    return parser


def main(argv: Optional[List[str]] = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    input_dir = Path(args.input).expanduser().resolve()
    if not input_dir.exists() or not input_dir.is_dir():
        print(f"[error] Input directory not found: {input_dir}", file=sys.stderr)
        return 1

    name = args.name.strip()
    if not name:
        print("[error] --name cannot be empty.", file=sys.stderr)
        return 1

    ffmpeg_bin = shutil.which(args.ffmpeg) or (
        args.ffmpeg if Path(args.ffmpeg).is_file() else None
    )
    if not ffmpeg_bin:
        print(
            f"[error] FFmpeg executable not found ('{args.ffmpeg}'). "
            "Please install FFmpeg and ensure it is on PATH, or pass --ffmpeg.",
            file=sys.stderr,
        )
        return 1

    clips = discover_voice_files(input_dir)
    if not clips:
        print(
            f"[error] No matching home_*, hiss_*, or cheer_* files found in {input_dir}. "
            f"Supported extensions: {', '.join(SUPPORTED_EXTENSIONS)}",
            file=sys.stderr,
        )
        return 1

    pack_id = sanitize_pack_id(args.id, name)
    output_path = (
        Path(args.output).expanduser().resolve()
        if args.output
        else Path.cwd() / f"{pack_id}.hkvpack"
    )
    if output_path.suffix.lower() != ".hkvpack":
        output_path = output_path.with_suffix(".hkvpack")

    print(f"Packing voice pack '{name}' (id: {pack_id}) from {input_dir} ...")
    encoded_files: Dict[str, str] = {}
    total_mp3_bytes = 0

    with tempfile.TemporaryDirectory(prefix="hakimi_voice_pack_") as tmp_dir_str:
        work_dir = Path(tmp_dir_str)
        for voice_id, src_path in clips:
            mp3_bytes = process_clip(ffmpeg_bin, voice_id, src_path, work_dir)
            total_mp3_bytes += len(mp3_bytes)
            out_name = f"{voice_id}.mp3"
            encoded_files[out_name] = base64.b64encode(mp3_bytes).decode("ascii")
            print(f"  [ok] {src_path.name} -> {out_name} ({format_size(len(mp3_bytes))})")

    subtitle = args.subtitle.strip() or f"自定义精修音色 · {len(encoded_files)} 条语音"
    payload = {
        "format": PACK_FORMAT_V1,
        "id": pack_id,
        "name": name,
        "subtitle": subtitle,
        "files": encoded_files,
    }
    json_bytes = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode(
        "utf-8"
    )
    compressed = gzip.compress(json_bytes, compresslevel=9)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(compressed)

    print("-" * 56)
    print(f"Output : {output_path}")
    print(f"Clips  : {len(encoded_files)} files (raw MP3 total: {format_size(total_mp3_bytes)})")
    print(f"Size   : {format_size(len(compressed))} (.hkvpack GZip JSON)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
