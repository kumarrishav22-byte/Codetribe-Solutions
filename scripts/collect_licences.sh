#!/bin/bash
# Rebuilds Marginalia/Resources/Licences.txt from the exact package versions Xcode resolved.
# Run on a Mac before submitting to the App Store, and after updating packages:
#   scripts/collect_licences.sh
set -euo pipefail
cd "$(dirname "$0")/.."
out="Marginalia/Resources/Licences.txt"
packages="${1:-}"
if [ -z "$packages" ]; then
  packages="$PWD/.build-packages"
  xcodebuild -resolvePackageDependencies -project Marginalia.xcodeproj -scheme Marginalia -clonedSourcePackagesDirPath "$packages" >/dev/null
  packages="$packages/checkouts"
fi
rule="------------------------------------------------------------"
tmp="$(mktemp)"
{
  echo "Marginalia is built with the open-source software and fonts below."
  # Only packages that end up inside the app. The others are resolved but never linked.
  for name in swift-toolkit SwiftSoup Zip Fuzi ZIPFoundation DifferenceKit CryptoSwift; do
    file="$(find "$packages/$name" -maxdepth 1 -type f -iname 'licen[sc]e*' | head -1)"
    [ -n "$file" ] || { echo "No licence found for $name" >&2; exit 1; }
    printf '\n%s\n%s\n%s\n\n' "$rule" "$name" "$rule"; cat "$file"
  done
  fonts="$packages/swift-toolkit/Sources/Navigator/EPUB/Assets/Static/readium-css/fonts"
  for file in "$fonts"/LICENSE-*; do printf '\n%s\nFont: %s\n%s\n\n' "$rule" "$(basename "$file" .md | sed 's/^LICENSE-//')" "$rule"; cat "$file"; done
  printf '\n%s\nFont: OpenDyslexic\n%s\n\nCopyright (c) Abbie Gonzalez (https://abbiecod.es), with Reserved Font Name OpenDyslexic.\nLicensed under the SIL Open Font License, Version 1.1: https://openfontlicense.org\n' "$rule" "$rule"
} > "$tmp"
mv "$tmp" "$out"
echo "Wrote $out"
