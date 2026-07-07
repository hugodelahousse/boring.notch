#!/bin/bash
# capture-goldens.sh <set-name> [--keep-running]
# Drives the DEBUG build through the golden scenario list and saves screenshots to
# scripts/goldens/<set-name>/. Assumes the harness environment (test defaults, black
# wallpaper) — sets it up itself and tears it down unless --keep-running.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/harness-lib.sh"

SET="${1:?usage: capture-goldens.sh <set-name> [--keep-running]}"
KEEP="${2:-}"
DEST="$HERE/goldens/$SET"
mkdir -p "$DEST"

CTL="$HERE/notchctl"
SHOT="$HERE/notch-shot.sh"
SETTLE=1.2

shot() { sleep "$SETTLE"; bash "$SHOT" "$DEST/$1.png"; echo "[goldens] captured $1"; }
ctl()  { bash "$CTL" --no-reply "$1"; sleep 0.3; }

harness_setup

# Deterministic rendering for every scenario.
ctl '{"cmd":"animations","scale":0}'
ctl '{"cmd":"close"}'
ctl '{"cmd":"music","action":"stop"}'
ctl '{"cmd":"hud","show":false}'
ctl '{"cmd":"battery","show":false}'

# 1. closed, fully idle (face disabled by test profile)
shot closed-idle

# 2. closed, idle face
ctl '{"cmd":"defaults","key":"showNotHumanFace","bool":true}'
shot closed-face
ctl '{"cmd":"defaults","key":"showNotHumanFace","bool":false}'

# 3. closed, music live activity
ctl '{"cmd":"music","action":"play","title":"Golden Song","artist":"Test Artist"}'
shot closed-music
ctl '{"cmd":"music","action":"stop"}'

# 4. closed, inline HUD (volume)
ctl '{"cmd":"defaults","key":"inlineOSD","bool":true}'
ctl '{"cmd":"hud","type":"volume","value":0.62,"durationMs":60000}'
shot closed-hud-inline-volume
ctl '{"cmd":"hud","show":false}'

# 5. closed, standard (below-notch) HUD (volume)
ctl '{"cmd":"defaults","key":"inlineOSD","bool":false}'
ctl '{"cmd":"hud","type":"volume","value":0.62,"durationMs":60000}'
shot closed-hud-standard-volume
ctl '{"cmd":"hud","show":false}'

# 6. closed, battery notification
ctl '{"cmd":"battery","show":true,"level":80,"charging":true,"durationMs":60000}'
shot closed-battery
ctl '{"cmd":"battery","show":false}'

# 7. dual-slot: music chin + standard volume HUD below
ctl '{"cmd":"music","action":"play","title":"Golden Song","artist":"Test Artist"}'
ctl '{"cmd":"hud","type":"volume","value":0.62,"durationMs":60000}'
shot closed-music-plus-standard-hud
ctl '{"cmd":"hud","show":false}'
ctl '{"cmd":"music","action":"stop"}'

# 8. open, home tab (music injected so album art area is deterministic)
ctl '{"cmd":"music","action":"play","title":"Golden Song","artist":"Test Artist"}'
ctl '{"cmd":"open"}'
ctl '{"cmd":"selectTab","id":"home"}'
shot open-home

# 9. open, shelf tab
ctl '{"cmd":"selectTab","id":"shelf"}'
shot open-shelf
ctl '{"cmd":"close"}'
ctl '{"cmd":"music","action":"stop"}'

# Re-enable animations even if earlier steps failed (trap covers set -e exits).
ctl '{"cmd":"animations","scale":1}'

if [[ "$KEEP" != "--keep-running" ]]; then
    harness_teardown
fi
echo "[goldens] set '$SET' complete: $DEST"
