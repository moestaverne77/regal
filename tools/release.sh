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

# Nummer schon vergeben? Dann gäbe es kein Update (und gh würde erst nach dem Bauen scheitern).
git fetch --tags -q
if gh release view "v$VERSION" >/dev/null 2>&1 || git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
  echo "Version $VERSION gibt es schon. Bereits vergeben:"; git tag | sort -V | tail -3
  echo "Nimm eine höhere Nummer, z. B. $(echo "$VERSION" | awk -F. '{print $1"."$2"."$3+1}')"; exit 1
fi

# Build-Nummer hochzählen, Version setzen
BUILD=$(( $(grep -E 'CURRENT_PROJECT_VERSION' project.yml | head -1 | grep -oE '[0-9]+') + 1 ))
sed -i '' -E "s/(MARKETING_VERSION: )\"[^\"]*\"/\1\"$VERSION\"/; s/(CURRENT_PROJECT_VERSION: )\"[^\"]*\"/\1\"$BUILD\"/" project.yml

# Team-ID (developer.apple.com › Membership). Ohne sie wird wie bisher ad-hoc signiert (ohne Notarisierung).
TEAM_ID="${TEAM_ID:-$(grep -E '^\s*DEVELOPMENT_TEAM:' project.yml | head -1 | sed -E 's/.*"([^"]*)".*/\1/')}"
PROFILE="${NOTARY_PROFILE:-regal-notary}"

xcodegen generate
rm -rf build/Build/Products/Release
if [[ -n "$TEAM_ID" ]]; then
  echo "Signiere mit Developer ID (Team $TEAM_ID) …"
  SIGN_ARGS=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Developer ID Application" "DEVELOPMENT_TEAM=$TEAM_ID" \
             OTHER_CODE_SIGN_FLAGS=--timestamp ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
else
  echo "Keine Team-ID gefunden – ad-hoc signiert, nicht notarisiert."
  SIGN_ARGS=(CODE_SIGN_IDENTITY="-")
fi
BUILD_LOG="build/build.log"; mkdir -p build
xcodebuild -scheme Regal -destination 'platform=macOS' -configuration Release \
  -derivedDataPath build "${SIGN_ARGS[@]}" build > "$BUILD_LOG" 2>&1 || true
grep -E "error:|BUILD" "$BUILD_LOG" | head -30 || true
APP="build/Build/Products/Release/Regal.app"
if ! grep -q "BUILD SUCCEEDED" "$BUILD_LOG" || [[ ! -d "$APP" ]]; then
  echo "Build fehlgeschlagen. Nichts wurde veröffentlicht. Vollständiges Protokoll: $BUILD_LOG"
  git checkout project.yml; exit 1
fi

if [[ -n "$TEAM_ID" ]]; then
  codesign --verify --deep --strict --verbose=2 "$APP"
  echo "Notarisiere bei Apple (dauert meist 1–5 Minuten) …"
  TMP="build/notarize.zip"; rm -f "$TMP"
  ditto -c -k --keepParent "$APP" "$TMP"
  xcrun notarytool submit "$TMP" --keychain-profile "$PROFILE" --wait \
    || { echo "Notarisierung fehlgeschlagen. Einmalig einrichten: xcrun notarytool store-credentials $PROFILE"; git checkout project.yml; exit 1; }
  xcrun stapler staple "$APP"
  spctl --assess --type execute -v "$APP" || { echo "Gatekeeper lehnt die App ab."; git checkout project.yml; exit 1; }
fi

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
