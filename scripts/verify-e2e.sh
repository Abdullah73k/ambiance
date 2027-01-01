#!/usr/bin/env bash
# End-to-end verification of Ambiance's headless daemon, hardened 0600 ctl.sock,
# playback/timer/view/theme transitions, strict layout linting, and Retina 2x screenshots.
set -euo pipefail

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
BIN="${1:-}"
TMP_DIR="$(mktemp -d /tmp/ambiance-e2e-XXXXXX)"
SOCK="$TMP_DIR/ctl.sock"
DAEMON_PID=""

cleanup() {
    if [ -n "$DAEMON_PID" ] && kill -0 "$DAEMON_PID" 2>/dev/null; then
        kill -TERM "$DAEMON_PID" 2>/dev/null || true
        wait "$DAEMON_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

if [ -z "$BIN" ]; then
    export PATH="$HOME/.blood/bin:$PATH"
    BIN="$TMP_DIR/ambiance"
    echo "==> Building binary for E2E verification..."
    (cd "$ROOT" && blood build -o "$BIN")
fi

run_ctl() {
    "$BIN" ctl --socket "$SOCK" "$@"
}

assert_json() {
    local label="$1"
    local payload="$2"
    local expr="$3"
    python3 - "$label" "$payload" "$expr" <<'PY'
import json, sys
label, raw, expr = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    d = json.loads(raw)
except Exception as e:
    print(f"FAIL [{label}]: invalid JSON: {e}\nraw={raw!r}", file=sys.stderr)
    sys.exit(1)
if not eval(expr, {"__builtins__": {"len": len, "isinstance": isinstance}}, {"d": d}):
    print(f"FAIL [{label}]: assertion failed: {expr}\npayload={json.dumps(d, indent=2)}", file=sys.stderr)
    sys.exit(1)
print(f"  [PASS] {label}")
PY
}

echo "==> Starting zero-window demo daemon on $SOCK..."
"$BIN" --demo --headless-daemon --socket "$SOCK" >"$TMP_DIR/daemon.log" 2>&1 &
DAEMON_PID=$!

# 1. Wait for socket to appear and verify 0600 permissions
SOCK_READY=0
for _ in $(seq 1 50); do
    if [ -S "$SOCK" ]; then
        SOCK_READY=1
        break
    fi
    sleep 0.1
done
if [ "$SOCK_READY" -ne 1 ]; then
    echo "FAIL: ctl.sock did not appear" >&2
    cat "$TMP_DIR/daemon.log" >&2 || true
    exit 1
fi
python3 - "$SOCK" <<'PY'
import os, stat, sys
mode = stat.S_IMODE(os.lstat(sys.argv[1]).st_mode)
assert mode == 0o600, f"expected 0600 socket permissions, got {oct(mode)}"
print("  [PASS] ctl.sock permissions verified (0600)")
PY

# 2. status & tracks
OUT="$(run_ctl status)"
assert_json "ctl status (demo)" "$OUT" \
    'd["ok"] is True and d["demo_mode"] is True and d["headless"] is True and d["track_count"] == 10 and d["active_track_id"] == "elysium" and d["playing"] is True'

OUT="$(run_ctl tracks)"
assert_json "ctl tracks" "$OUT" \
    'd["ok"] is True and d["count"] == 10 and d["tracks"][0]["id"] == "elysium" and d["tracks"][3]["id"] == "kyoto-beta-am"'

# 3. Playback transitions: play, pause, toggle, next, prev, volume, timer, glass
OUT="$(run_ctl play kyoto-beta-am)"
assert_json "ctl play kyoto-beta-am" "$OUT" 'd["ok"] is True and d["active_track_id"] == "kyoto-beta-am" and d["playing"] is True'

OUT="$(run_ctl pause)"
assert_json "ctl pause" "$OUT" 'd["ok"] is True and d["playing"] is False'

OUT="$(run_ctl toggle)"
assert_json "ctl toggle" "$OUT" 'd["ok"] is True and d["playing"] is True'

OUT="$(run_ctl next)"
assert_json "ctl next" "$OUT" 'd["ok"] is True and d["active_track_id"] == "gamma-space-40hz"'

OUT="$(run_ctl prev)"
assert_json "ctl prev" "$OUT" 'd["ok"] is True and d["active_track_id"] == "kyoto-beta-am"'

OUT="$(run_ctl volume 55)"
assert_json "ctl volume 55" "$OUT" 'd["ok"] is True and d["volume_pct"] == 55 and d["muted"] is False'

OUT="$(run_ctl timer 25)"
assert_json "ctl timer 25" "$OUT" 'd["ok"] is True and d["timer_active"] is True and d["timer_remaining_sec"] >= 1495'

OUT="$(run_ctl timer stop)"
assert_json "ctl timer stop" "$OUT" 'd["ok"] is True and d["timer_active"] is False'

OUT="$(run_ctl glass 75)"
assert_json "ctl glass 75" "$OUT" 'd["ok"] is True and d["glass_opacity_pct"] == 75'

# 4. Inspect all 4 views across OpenCode & Sakura schemes in Dark & Light modes asserting lint_findings == 0
for sc in opencode sakura vesper; do
    OUT="$(run_ctl scheme "$sc")"
    assert_json "ctl scheme $sc" "$OUT" "d['ok'] is True and d['scheme'] == '$sc'"
    for th in dark light; do
        OUT="$(run_ctl theme "$th")"
        assert_json "ctl theme $th ($sc)" "$OUT" "d['ok'] is True and d['theme'] == '$th' and d['scheme'] == '$sc'"
        for v in player library science settings; do
            OUT="$(run_ctl view "$v")"
            assert_json "ctl view $v ($sc $th)" "$OUT" "d['ok'] is True and d['view'] == '$v'"
            INS="$(run_ctl inspect)"
            assert_json "ctl inspect ($v $sc $th)" "$INS" \
                "d['ok'] is True and d['view'] == '$v' and d['theme'] == '$th' and d['scheme'] == '$sc' and d['lint_findings'] == 0 and d['node_count'] > 8"
        done
    done
done

# 5. Retina 2x screenshot verification (required on macOS)
OUT="$(run_ctl scheme opencode)"
OUT="$(run_ctl theme dark)"
OUT="$(run_ctl view player)"
OUT="$(run_ctl play elysium)"
SHOT_PATH="$TMP_DIR/e2e-player-opencode.png"
set +e
SHOT_OUT="$(run_ctl screenshot "$SHOT_PATH")"
SHOT_RC=$?
set -e
if [ "$(uname -s)" = "Darwin" ]; then
    if [ "$SHOT_RC" -ne 0 ]; then
        echo "FAIL: screenshot failed on macOS: $SHOT_OUT" >&2
        exit 1
    fi
    assert_json "ctl screenshot (Retina 2x)" "$SHOT_OUT" \
        'd["ok"] is True and d["width"] == 680 and d["height"] == 896 and d["lint_findings"] == 0'
    python3 - "$SHOT_PATH" <<'PY'
import struct, sys
data = open(sys.argv[1], "rb").read()
assert data[:8] == b"\x89PNG\r\n\x1a\n", "invalid PNG signature"
w, h = struct.unpack(">II", data[16:24])
assert w == 680 and h == 896, (w, h)
print(f"  [PASS] Retina PNG verified: {w}x{h} ({len(data)} bytes)")
PY
else
    if [ "$SHOT_RC" -eq 0 ]; then
        assert_json "ctl screenshot (Linux)" "$SHOT_OUT" 'd["ok"] is True and d["lint_findings"] == 0'
    else
        echo "  [INFO] headless GPU screenshot unavailable on this Linux host (skipping PNG assertion)"
    fi
fi

# 6. hide, show, logs, quit & socket cleanup
OUT="$(run_ctl hide)"
assert_json "ctl hide" "$OUT" 'd["ok"] is True and d["panel_visible"] is False'

OUT="$(run_ctl show)"
assert_json "ctl show" "$OUT" 'd["ok"] is True and d["panel_visible"] is True'

OUT="$(run_ctl logs --limit 15)"
assert_json "ctl logs --limit 15" "$OUT" 'd["ok"] is True and d["count"] >= 5 and len(d["entries"]) == d["count"]'

OUT="$(run_ctl logs --clear)"
assert_json "ctl logs --clear" "$OUT" 'd["ok"] is True and d["cleared"] is True and d["count"] == 1'

OUT="$(run_ctl quit)"
assert_json "ctl quit" "$OUT" 'd["ok"] is True and d["quitting"] is True'

WAIT_OK=0
for _ in $(seq 1 40); do
    if ! kill -0 "$DAEMON_PID" 2>/dev/null; then
        WAIT_OK=1
        break
    fi
    sleep 0.1
done
if [ "$WAIT_OK" -ne 1 ]; then
    echo "FAIL: headless daemon did not exit cleanly after ctl quit" >&2
    exit 1
fi
wait "$DAEMON_PID"
DAEMON_PID=""
if [ -e "$SOCK" ]; then
    echo "FAIL: socket file $SOCK was not cleaned up on exit" >&2
    exit 1
fi
echo "  [PASS] daemon exited cleanly with code 0 and removed ctl.sock"
echo "==> E2E verification PASSED."
