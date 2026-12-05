#!/bin/bash
# Zeigt, wie oft jede Version von Regal heruntergeladen wurde (Zähler von GitHub, keine Daten aus der App).
# Aufruf:  tools/downloads.sh
set -euo pipefail
command -v gh >/dev/null || { echo "gh fehlt: brew install gh && gh auth login"; exit 1; }
REPO="moestaverne77/regal"
gh api "repos/$REPO/releases" --paginate \
  --jq '.[] | [.tag_name, (.published_at[0:10]), ([.assets[].download_count] | add // 0)] | @tsv' |
awk -F'\t' 'BEGIN { printf "%-10s %-12s %s\n", "Version", "Veröffentlicht", "Downloads"; total = 0 }
            { printf "%-10s %-14s %d\n", $1, $2, $3; total += $3 }
            END { printf "\nGesamt: %d Downloads\n", total }'
