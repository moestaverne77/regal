#!/bin/bash
# Baut Regal lokal und veröffentlicht die fertige App als GitHub-Release.
# Aufruf:  tools/release.sh 0.2.0 "Kurzbeschreibung der Änderungen"
# Voraussetzung: gh (brew install gh) und einmal `gh auth login`.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
NOTES="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Aufruf: tools/release.sh 0.2.0 [\"Hinweise\"]"; exit 1; }
command -v gh >/dev/null || { echo "gh fehlt: brew install gh && gh auth login"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Bei GitHub nicht angemeldet: gh auth login"; exit 1; }
command -v xcodegen >/dev/null || { echo "xcodegen fehlt: brew install xcodegen"; exit 1; }
if [[ -n "$(git status --porcelain)" ]]; then echo "Es gibt ungesicherte Änderungen. Erst committen:"; git status --short; exit 1; fi
git pull --ff-only

# Build-Nummer hochzählen, Version setzen
BUILD=$(( $(grep -E 'CURRENT_PROJECT_VERSION' project.yml | head -1 | grep -oE '[0-9]+') + 1 ))
sed -i '' -E "s/(MARKETING_VERSION: )\"[^\"]*\"/\1\"$VERSION\"/; s/(CURRENT_PROJECT_VERSION: )\"[^\"]*\"/\1\"$BUILD\"/" project.yml

xcodegen generate
rm -rf build/Build/Products/Release
xcodebuild -scheme Regal -destination 'platform=macOS' -configuration Release \
  -derivedDataPath build CODE_SIGN_IDENTITY="-" build | grep -E "error:|BUILD" || true
APP="build/Build/Products/Release/Regal.app"
[[ -d "$APP" ]] || { echo "Build fehlgeschlagen."; git checkout project.yml; exit 1; }

ZIP="build/Regal-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

git add project.yml
git diff --cached --quiet || git commit -m "Version $VERSION"
git push

if [[ -n "$NOTES" ]]; then
  gh release create "v$VERSION" "$ZIP" --title "Regal $VERSION" --notes "$NOTES"
else
  gh release create "v$VERSION" "$ZIP" --title "Regal $VERSION" --generate-notes
fi
echo "✓ Regal $VERSION veröffentlicht: $(gh release view "v$VERSION" --json url -q .url)"
