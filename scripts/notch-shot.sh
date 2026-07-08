#!/bin/bash
# notch-shot.sh <output.png> — screenshot ONLY the notch window of the dev build.
# Uses `screencapture -l <windowID>` (window-only capture: no menu bar, no wallpaper,
# no background windows — deterministic pixels). Window ID comes from the DebugBridge
# windowInfo command; picks the window on the selected screen. -o omits the shadow,
# which varies with hover state.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

OUT="${1:?usage: notch-shot.sh <output.png>}"

INFO="$(bash "$HERE/notchctl" '{"cmd":"windowInfo"}')"
WINDOW_ID="$(python3 -c '
import json, sys
d = json.loads(sys.argv[1])
selected = d.get("selectedScreenUUID", "")
windows = d.get("windows", [])
if not windows:
    sys.exit("no notch windows reported")
for w in windows:
    if w.get("screenUUID") == selected:
        print(w["windowID"]); break
else:
    print(windows[0]["windowID"])
' "$INFO")"

# Window-only capture fails for windows in the private CGSSpace on some macOS
# versions; fall back to a region crop of the built-in display (top-center strip).
if ! screencapture -x -o -l "$WINDOW_ID" "$OUT" 2>/dev/null; then
    TMP="$(mktemp /tmp/notch-full-XXXX).png"
    trap 'rm -f "$TMP"' EXIT
    screencapture -x -D 1 "$TMP"
    WIDTH="$(magick identify -format '%w' "$TMP")"
    [[ "$WIDTH" == "3024" ]] || { echo "[notch-shot] main display ${WIDTH}px, expected 3024" >&2; exit 1; }
    # 1400x480 @2x centered on the notch; excludes clock/menus poorly — compare with
    # a mask or higher fuzz until window capture is fixed.
    magick "$TMP" -crop 1400x480+812+0 +repage "$OUT"
fi
