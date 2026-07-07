#!/bin/bash
# compare-goldens.sh <golden-set> <candidate-set> [max-AE]
# Numerically compares two golden sets with ImageMagick. Prints a table of absolute-error
# pixel counts (2% fuzz) and exits non-zero if any scenario exceeds max-AE (default 0).

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

GOLD="$HERE/goldens/${1:?usage: compare-goldens.sh <golden-set> <candidate-set> [max-AE]}"
CAND="$HERE/goldens/${2:?need candidate set}"
MAX_AE="${3:-0}"
FUZZ="${NOTCH_COMPARE_FUZZ:-2%}"

[[ -d "$GOLD" ]] || { echo "missing $GOLD" >&2; exit 1; }
[[ -d "$CAND" ]] || { echo "missing $CAND" >&2; exit 1; }

fail=0
printf '%-36s %12s  %s\n' "scenario" "AE(px)" "verdict"
for g in "$GOLD"/*.png; do
    name="$(basename "$g" .png)"
    c="$CAND/$name.png"
    if [[ ! -f "$c" ]]; then
        printf '%-36s %12s  %s\n' "$name" "-" "MISSING in candidate"
        fail=1
        continue
    fi
    ae="$(magick compare -metric AE -fuzz "$FUZZ" "$g" "$c" null: 2>&1 || true)"
    ae="${ae%%.*}"   # AE can print as float
    if [[ ! "$ae" =~ ^[0-9]+$ ]]; then
        printf '%-36s %12s  %s\n' "$name" "?" "COMPARE ERROR: $ae"
        fail=1
    elif (( ae > MAX_AE )); then
        printf '%-36s %12s  %s\n' "$name" "$ae" "FAIL (> $MAX_AE)"
        fail=1
    else
        printf '%-36s %12s  %s\n' "$name" "$ae" "ok"
    fi
done

# Flag extras in candidate not present in golden (coverage drift).
for c in "$CAND"/*.png; do
    name="$(basename "$c" .png)"
    [[ -f "$GOLD/$name.png" ]] || printf '%-36s %12s  %s\n' "$name" "-" "extra in candidate"
done

exit $fail
