#!/usr/bin/env bash
# Fetch Ambiance's 10 scientifically-backed focus audio loops (.m4a) and moving
# thumbnail loops (.gif) from YouTube using yt-dlp + ffmpeg.
#
# Usage:
#   scripts/fetch-tracks.sh [--out-dir DIR] [--track ID] [--gif-only] [--audio-only] [--force] [--duration SEC]
#
# Default output directory:
#   $AMBIANCE_MEDIA_DIR, else ${XDG_DATA_HOME:-$HOME/.local/share}/ambiance/tracks
set -euo pipefail

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
CATALOG="$ROOT/tracks/catalog.json"

DEFAULT_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/ambiance/tracks"
OUT_DIR="${AMBIANCE_MEDIA_DIR:-$DEFAULT_DATA_DIR}"
FILTER_TRACK=""
GIF_ONLY=0
AUDIO_ONLY=0
FORCE=0
OVERRIDE_DURATION=""

while [ $# -gt 0 ]; do
  case "$1" in
    --out-dir)
      shift
      [ $# -gt 0 ] || { echo "error: --out-dir requires a path" >&2; exit 2; }
      OUT_DIR="$1"
      ;;
    --track)
      shift
      [ $# -gt 0 ] || { echo "error: --track requires a track id" >&2; exit 2; }
      FILTER_TRACK="$1"
      ;;
    --gif-only)   GIF_ONLY=1 ;;
    --audio-only) AUDIO_ONLY=1 ;;
    --force)      FORCE=1 ;;
    --duration)
      shift
      [ $# -gt 0 ] || { echo "error: --duration requires seconds" >&2; exit 2; }
      OVERRIDE_DURATION="$1"
      ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      exit 2
      ;;
  esac
  shift
done

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "error: ffmpeg is required (brew install ffmpeg)" >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "error: python3 is required" >&2
  exit 1
fi

YTDLP=()
if command -v yt-dlp >/dev/null 2>&1; then
  YTDLP=(yt-dlp)
elif command -v uvx >/dev/null 2>&1; then
  YTDLP=(uvx yt-dlp)
else
  echo "error: yt-dlp or uvx is required (brew install yt-dlp)" >&2
  exit 1
fi

JS_ARGS=()
if command -v node >/dev/null 2>&1; then
  JS_ARGS=(--js-runtimes "node:$(command -v node)")
elif command -v deno >/dev/null 2>&1; then
  JS_ARGS=(--js-runtimes "deno:$(command -v deno)")
fi

mkdir -p "$OUT_DIR"
cp "$CATALOG" "$OUT_DIR/catalog.json"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fmt_hms() {
  local s="$1"
  printf "%02d:%02d:%02d" $((s / 3600)) $(((s % 3600) / 60)) $((s % 60))
}

fetch_one() {
  local id="$1"
  local url="$2"
  local a_start="$3"
  local a_dur="$4"
  local g_start="$5"
  local g_crop="$6"

  if [ -n "$OVERRIDE_DURATION" ]; then
    a_dur="$OVERRIDE_DURATION"
  fi

  local out_m4a="$OUT_DIR/${id}.m4a"
  local out_gif="$OUT_DIR/${id}.gif"

  # 1. Audio seamless loop (.m4a, EBU R128 -16 LUFS, 4s equal-power crossfade seam)
  if [ "$GIF_ONLY" = 0 ] && { [ "$FORCE" = 1 ] || [ ! -s "$out_m4a" ]; }; then
    local xf=4
    local raw_end=$((a_start + a_dur + xf))
    local sec_spec="*$(fmt_hms "$a_start")-$(fmt_hms "$raw_end")"
    echo "==> [$id] Fetching audio ($sec_spec)..."
    rm -f "$WORK/${id}_audio."*
    "${YTDLP[@]}" "${JS_ARGS[@]+"${JS_ARGS[@]}"}" \
      --no-playlist \
      --download-sections "$sec_spec" \
      -f "ba[acodec^=opus]/ba/bestaudio" \
      -o "$WORK/${id}_audio.%(ext)s" \
      --force-overwrites \
      --quiet --no-warnings \
      "$url" < /dev/null

    local raw_audio=""
    for cand in "$WORK/${id}_audio."*; do
      [ -f "$cand" ] && raw_audio="$cand" && break
    done
    [ -n "$raw_audio" ] || { echo "error: audio download failed for $id" >&2; exit 1; }

    # Seamless loop crossfade: blend final 4s onto the opening 4s and normalize to -16 LUFS
    ffmpeg -nostdin -y -v error -i "$raw_audio" \
      -filter_complex "[0:a]loudnorm=I=-16:TP=-1.5:LRA=11,asplit=2[a1][a2];[a1]atrim=start=${xf}:end=$((a_dur + xf)),asetpts=PTS-STARTPTS[main];[a2]atrim=start=0:end=${xf},asetpts=PTS-STARTPTS[head];[main][head]acrossfade=d=${xf}:c1=tri:c2=tri[out]" \
      -map "[out]" \
      -c:a aac -b:a 96k -ar 48000 -ac 2 -movflags +faststart \
      "$WORK/${id}.m4a" < /dev/null
    mv "$WORK/${id}.m4a" "$out_m4a"
    echo "    wrote $out_m4a ($(du -sh "$out_m4a" | awk '{print $1}'))"
  else
    [ "$GIF_ONLY" = 0 ] && echo "==> [$id] audio exists, skipping ($out_m4a)"
  fi

  # 2. Moving thumbnail GIF (seamless boomerang loop, 280x158, 10fps, 128-color palette)
  if [ "$AUDIO_ONLY" = 0 ] && { [ "$FORCE" = 1 ] || [ ! -s "$out_gif" ]; }; then
    local g_end=$((g_start + 3))
    local g_spec="*$(fmt_hms "$g_start")-$(fmt_hms "$g_end")"
    echo "==> [$id] Fetching moving thumbnail clip ($g_spec)..."
    rm -f "$WORK/${id}_vid."* "$WORK/${id}_pal.png"
    "${YTDLP[@]}" "${JS_ARGS[@]+"${JS_ARGS[@]}"}" \
      --no-playlist \
      --download-sections "$g_spec" \
      -f "bv[height<=480][ext=mp4]/bv[height<=480]/b[height<=480]/best" \
      -o "$WORK/${id}_vid.%(ext)s" \
      --force-overwrites \
      --quiet --no-warnings \
      "$url" < /dev/null

    local raw_vid=""
    for cand in "$WORK/${id}_vid."*; do
      [ -f "$cand" ] && raw_vid="$cand" && break
    done
    [ -n "$raw_vid" ] || { echo "error: video clip download failed for $id" >&2; exit 1; }

    local crop_vf=""
    if [ -n "$g_crop" ]; then
      crop_vf="crop=${g_crop},"
    fi
    # Scale/crop to 280x158 (16:9), create smooth ping-pong boomerang loop (2.0s fwd + 1.8s rev = ~3.8s seamless loop)
    local base_vf="${crop_vf}fps=10,scale=280:158:force_original_aspect_ratio=increase:flags=lanczos,crop=280:158,trim=duration=2.0,setpts=PTS-STARTPTS"
    ffmpeg -nostdin -y -v error -i "$raw_vid" \
      -filter_complex "[0:v]${base_vf},split=2[fwd][rev0];[rev0]reverse,trim=start=0.1:end=1.9,setpts=PTS-STARTPTS[rev];[fwd][rev]concat=n=2:v=1:a=0,split=2[s0][s1];[s0]palettegen=max_colors=112:stats_mode=diff[p];[s1][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" \
      -loop 0 \
      "$WORK/${id}.gif" < /dev/null
    mv "$WORK/${id}.gif" "$out_gif"
    echo "    wrote $out_gif ($(du -sh "$out_gif" | awk '{print $1}'))"
  else
    [ "$AUDIO_ONLY" = 0 ] && echo "==> [$id] gif exists, skipping ($out_gif)"
  fi
}

MANIFEST="$WORK/manifest.tsv"
python3 - "$CATALOG" "$FILTER_TRACK" > "$MANIFEST" <<'PY'
import json, sys
cat = json.load(open(sys.argv[1]))
filt = sys.argv[2]
for t in cat["tracks"]:
    if filt and t["id"] != filt:
        continue
    print("\t".join([
        t["id"],
        t["youtube_url"],
        str(t.get("audio_start_sec", 90)),
        str(t.get("audio_duration_sec", 360)),
        str(t.get("gif_start_sec", 180)),
        t.get("gif_crop", ""),
    ]))
PY

while IFS=$'\t' read -r id url a_start a_dur g_start g_crop <&3; do
  [ -n "$id" ] || continue
  fetch_one "$id" "$url" "$a_start" "$a_dur" "$g_start" "$g_crop"
done 3< "$MANIFEST"

echo "==> Done. Track library ready at: $OUT_DIR"
