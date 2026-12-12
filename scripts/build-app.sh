#!/bin/bash
# Builds build/ClaudeSnap.app and signs it with the local "ClaudeSnap Local Dev"
# identity from .signing/ (run scripts/setup-signing-keychain.sh once first).
#
#   scripts/build-app.sh            # release build into build/
#   scripts/build-app.sh --install  # ...and copy to ~/Applications
#
# The local keychain is added to your user keychain search list only while
# codesign runs, and the original list is restored on exit.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/ClaudeSnap.app"
KEYCHAIN="$ROOT/.signing/claudesnap-dev.keychain-db"
PASSWORD_FILE="$ROOT/.signing/keychain-password"
IDENTITY="ClaudeSnap Local Dev"
BUNDLE_ID="io.github.willemahmille.claudesnap"

if [[ ! -f "$KEYCHAIN" || ! -f "$PASSWORD_FILE" ]]; then
  echo "No signing keychain. Run scripts/setup-signing-keychain.sh first." >&2
  exit 1
fi

echo "==> Building (release)"
swift build -c release --package-path "$ROOT"
BIN_DIR="$(swift build -c release --package-path "$ROOT" --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ClaudeSnap" "$APP/Contents/MacOS/ClaudeSnap"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"

echo "==> Signing with \"$IDENTITY\""
ORIGINAL_KEYCHAINS=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"   # trim leading spaces
  line="${line#\"}"
  line="${line%\"}"
  [[ -n "$line" && "$line" != "$KEYCHAIN" ]] && ORIGINAL_KEYCHAINS+=("$line")
done < <(security list-keychains -d user)

restore_keychains() {
  security list-keychains -d user -s "${ORIGINAL_KEYCHAINS[@]}"
}
trap restore_keychains EXIT

security unlock-keychain -p "$(<"$PASSWORD_FILE")" "$KEYCHAIN"
security list-keychains -d user -s "$KEYCHAIN" "${ORIGINAL_KEYCHAINS[@]}"

FINGERPRINT="$(security find-certificate -c "$IDENTITY" -Z "$KEYCHAIN" | awk '/SHA-1 hash:/ {print $3}')"
codesign --force --options runtime --timestamp=none \
  --keychain "$KEYCHAIN" --sign "$FINGERPRINT" \
  --identifier "$BUNDLE_ID" "$APP"

restore_keychains
trap - EXIT

codesign --verify --strict --verbose=1 "$APP"
echo "==> Designated requirement:"
codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => /  /p'

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/ClaudeSnap.app"
  echo "==> Installing to $DEST"
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
fi
echo "Done: $APP"
