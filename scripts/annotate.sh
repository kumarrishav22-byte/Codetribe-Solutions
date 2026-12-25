#!/bin/bash
# Gathers matching log lines into one GitHub annotation, because each step may show only ten.
#   scripts/annotate.sh <error|warning|notice> <title> <pattern> <log>
found="$(grep -E "$3" "$4" | sed -E "s|${GITHUB_WORKSPACE:-$PWD}/||g" | cut -c1-300 | awk '!seen[$0]++' | head -60)"
[ -n "$found" ] || exit 0
found="${found//'%'/%25}"
echo "::$1 title=$2::${found//$'\n'/%0A}"
