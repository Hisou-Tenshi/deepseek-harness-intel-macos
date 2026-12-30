#!/usr/bin/env bash
# Mount a DeepSeek Harness DMG read-only and verify the app bundle inside it.
#
# Usage: verify-dmg.sh <path-to-dmg>
# Environment: EXPECTED_VERSION (default: 0.4.1-alpha.1)
set -euo pipefail

DMG="${1:?usage: verify-dmg.sh <path-to-dmg>}"
EXPECTED_VERSION="${EXPECTED_VERSION:-0.4.1-alpha.1}"
DMG="$(cd "$(dirname "$DMG")" && pwd)/$(basename "$DMG")"

MNT="$(mktemp -d "${TMPDIR:-/tmp}/dsh-dmg.XXXXXX")"
cleanup() {
  hdiutil detach "$MNT" -quiet >/dev/null 2>&1 || true
  rmdir "$MNT" 2>/dev/null || true
}
trap cleanup EXIT

hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MNT" -quiet
echo "[verify-dmg] mounted $DMG at $MNT"
ls -la "$MNT"

APP="$MNT/DeepSeek Harness.app"
test -d "$APP" || { echo "[verify-dmg] DeepSeek Harness.app missing from DMG" >&2; exit 1; }

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
archs="$(lipo -archs "$APP/Contents/MacOS/DeepSeek Harness")"
echo "[verify-dmg] version=$version build=$build bundle_id=$bundle_id archs=$archs"

test "$version" = "$EXPECTED_VERSION" || { echo "[verify-dmg] version mismatch (expected $EXPECTED_VERSION)" >&2; exit 1; }
test "$build" = "$EXPECTED_VERSION" || { echo "[verify-dmg] build mismatch (expected $EXPECTED_VERSION)" >&2; exit 1; }
case " $archs " in
  *" x86_64 "*) ;;
  *) echo "[verify-dmg] app is not x86_64: $archs" >&2; exit 1 ;;
esac

codesign --verify --deep --strict "$APP"
echo "[verify-dmg] app bundle signature verifies (ad-hoc / hardened runtime expected)"

HELPER_ROOT="$APP/Contents/Resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/dsh-cua-macos/native/bin"
# Upstream 0.4.x keeps only the target-architecture helper in the desktop runtime; arm64 is optional.
test -f "$HELPER_ROOT/darwin-x64/current.json" || { echo "[verify-dmg] missing darwin-x64 helper receipt" >&2; exit 1; }
if [ -f "$HELPER_ROOT/darwin-arm64/current.json" ]; then
  echo "[verify-dmg] darwin-arm64 helper receipt also present"
fi
X64_HELPER="$(find "$HELPER_ROOT/darwin-x64" -name dsh-cua-native -type f | head -1)"
test -n "$X64_HELPER" || { echo "[verify-dmg] missing x64 dsh-cua-native executable" >&2; exit 1; }
helper_archs="$(lipo -archs "$X64_HELPER")"
echo "[verify-dmg] x64 helper: $X64_HELPER ($helper_archs)"
case " $helper_archs " in
  *" x86_64 "*) ;;
  *) echo "[verify-dmg] x64 helper is not x86_64: $helper_archs" >&2; exit 1 ;;
esac
codesign --verify --deep --strict "$(dirname "$(dirname "$(dirname "$X64_HELPER")")")"
echo "[verify-dmg] notarized helper bundle signature verifies"

# Runtime descriptor must account for the helper files so the packaged runtime integrity check passes.
# In 0.4.x the descriptor lives inside app.asar (/dsh/desktop-runtime.json); older builds unpacked it.
DESCRIPTOR="$APP/Contents/Resources/app.asar.unpacked/dsh/desktop-runtime.json"
if [ -f "$DESCRIPTOR" ]; then
  count="$(grep -c 'cua-macos/native/bin' "$DESCRIPTOR" || true)"
else
  count="$(grep -a -o 'cua-macos/native/bin' "$APP/Contents/Resources/app.asar" | wc -l | tr -d ' ')"
fi
echo "[verify-dmg] desktop-runtime.json helper entries: $count"
test "$count" -ge 5 || { echo "[verify-dmg] runtime descriptor lacks helper entries" >&2; exit 1; }

# Built-in CLI version (uses Electron's Node runtime inside the bundle).
cli_version="$("$APP/Contents/Resources/runtime/cli/bin/dsh" --version 2>/dev/null | head -1 || true)"
echo "[verify-dmg] bundled CLI version: $cli_version"
test "$cli_version" = "$EXPECTED_VERSION" || { echo "[verify-dmg] bundled CLI version mismatch" >&2; exit 1; }

echo "[verify-dmg] OK"
