#!/bin/bash
# Shared helpers for the boring.notch visual verification harness (dev tooling, not shipped).
# Everything here is DEBUG-workflow-only and machine-local.

set -euo pipefail

BUNDLE_ID="theboringteam.boringnotch"
_LIB_PATH="${BASH_SOURCE[0]:-${(%):-%N}}"   # bash or zsh
PROJECT_DIR="$(cd "$(dirname "$_LIB_PATH")/.." && pwd)"
SCRATCH="${NOTCH_HARNESS_SCRATCH:-$HOME/.cache/notch-harness}"
REPLY_FILE="$HOME/Library/Containers/$BUNDLE_ID/Data/tmp/notch-debug-reply.json"
BACKUP_PLIST="$SCRATCH/user-defaults-backup.plist"
WALLPAPER_STATE="$SCRATCH/wallpaper-backup.txt"
BLACK_WALLPAPER="$SCRATCH/black.png"

mkdir -p "$SCRATCH"

built_products_dir() {
    xcodebuild -project "$PROJECT_DIR/boringNotch.xcodeproj" -scheme boringNotch \
        -configuration Debug -showBuildSettings 2>/dev/null \
        | awk -F' = ' '/ BUILT_PRODUCTS_DIR =/{print $2; exit}'
}

build_app() {
    echo "[harness] building Debug…"
    xcodebuild -project "$PROJECT_DIR/boringNotch.xcodeproj" -scheme boringNotch \
        -configuration Debug build 2>&1 | tail -5
}

quit_app() {
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
    sleep 1
    pkill -x boringNotch 2>/dev/null || true
    sleep 0.5
}

launch_dev_build() {
    local app_path
    app_path="$(built_products_dir)/boringNotch.app"
    [[ -d "$app_path" ]] || { echo "[harness] dev build not found at $app_path" >&2; exit 1; }
    open "$app_path"
    sleep 3   # window creation + first layout
}

backup_defaults() {
    if [[ ! -f "$BACKUP_PLIST" ]]; then
        defaults export "$BUNDLE_ID" "$BACKUP_PLIST"
        echo "[harness] defaults backed up to $BACKUP_PLIST"
    else
        echo "[harness] defaults backup already exists (not overwriting): $BACKUP_PLIST"
    fi
}

restore_defaults() {
    if [[ -f "$BACKUP_PLIST" ]]; then
        defaults delete "$BUNDLE_ID" 2>/dev/null || true
        defaults import "$BUNDLE_ID" "$BACKUP_PLIST"
        echo "[harness] defaults restored"
    fi
}

# Deterministic test profile applied on top of the user's defaults (backup first!).
apply_test_profile() {
    # Always reset animation controls: a crashed capture run must never leave
    # the app with animations disabled.
    defaults write "$BUNDLE_ID" enableOpeningAnimation -bool true
    defaults write "$BUNDLE_ID" animationSpeedMultiplier -float 1.0
    defaults write "$BUNDLE_ID" firstLaunch -bool false
    defaults write "$BUNDLE_ID" hideFromScreenRecording -bool false   # notch must be capturable
    defaults write "$BUNDLE_ID" showCalendar -bool true
    defaults write "$BUNDLE_ID" boringShelf -bool true
    defaults write "$BUNDLE_ID" showNotHumanFace -bool false
    defaults write "$BUNDLE_ID" showOnAllDisplays -bool false
    defaults write "$BUNDLE_ID" enableShadow -bool true
    defaults write "$BUNDLE_ID" cornerRadiusScaling -bool true
    # Pin to the built-in (notch) display; UUID resolved at runtime.
    local uuid
    uuid="$(builtin_display_uuid)"
    if [[ -n "$uuid" ]]; then
        defaults write "$BUNDLE_ID" preferred_screen_uuid -string "$uuid"
    fi
}

builtin_display_uuid() {
    # NSScreen -> CGDisplayCreateUUIDFromDisplayID for the built-in display.
    swift - <<'EOF' 2>/dev/null
import AppKit
for screen in NSScreen.screens {
    guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
    if CGDisplayIsBuiltin(num) != 0, let uuid = CGDisplayCreateUUIDFromDisplayID(num)?.takeRetainedValue() {
        print(CFUUIDCreateString(nil, uuid)! as String)
    }
}
EOF
}

set_black_wallpaper() {
    [[ -f "$BLACK_WALLPAPER" ]] || magick -size 64x64 xc:black "$BLACK_WALLPAPER"
    if [[ ! -f "$WALLPAPER_STATE" ]]; then
        osascript -e 'tell application "System Events" to get picture of desktop 1' > "$WALLPAPER_STATE" 2>/dev/null || true
    fi
    osascript -e "tell application \"System Events\" to set picture of every desktop to \"$BLACK_WALLPAPER\"" >/dev/null
}

restore_wallpaper() {
    if [[ -s "$WALLPAPER_STATE" ]]; then
        local prev
        prev="$(cat "$WALLPAPER_STATE")"
        osascript -e "tell application \"System Events\" to set picture of every desktop to \"$prev\"" >/dev/null 2>&1 || true
        rm -f "$WALLPAPER_STATE"
    fi
}

# Window-only capture (screencapture -l) makes wallpaper/menu-bar state irrelevant,
# so setup no longer touches the desktop picture.
harness_setup() {
    backup_defaults
    quit_app
    apply_test_profile
    launch_dev_build
}

harness_teardown() {
    quit_app
    restore_defaults
    if [[ -d "/Applications/boringNotch.app" ]]; then
        open -a "/Applications/boringNotch.app" || true
        echo "[harness] relaunched installed boringNotch"
    fi
}
