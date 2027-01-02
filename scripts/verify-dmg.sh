#!/usr/bin/env bash
# Mount a DeepSeek Harness DMG read-only and verify the app bundle inside it.
#
# Usage: verify-dmg.sh <path-to-dmg>
# Environment: EXPECTED_VERSION (default: 0.4.1-alpha.2)
set -euo pipefail

DMG="${1:?usage: verify-dmg.sh <path-to-dmg>}"
EXPECTED_VERSION="${EXPECTED_VERSION:-0.4.1-alpha.2}"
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
HELPER_BUNDLE_ID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["bundle"])' "$HELPER_ROOT/darwin-x64/current.json")"
test -d "$HELPER_ROOT/darwin-x64/$HELPER_BUNDLE_ID/DSH Computer Use.app" || {
  echo "[verify-dmg] helper bundle named by current.json is missing" >&2; exit 1;
}
X64_HELPER="$(find "$HELPER_ROOT/darwin-x64" -name dsh-cua-native -type f | head -1)"
test -n "$X64_HELPER" || { echo "[verify-dmg] missing x64 dsh-cua-native executable" >&2; exit 1; }
helper_archs="$(lipo -archs "$X64_HELPER")"
echo "[verify-dmg] x64 helper: $X64_HELPER ($helper_archs)"
case " $helper_archs " in
  *" x86_64 "*) ;;
  *) echo "[verify-dmg] x64 helper is not x86_64: $helper_archs" >&2; exit 1 ;;
esac
HELPER_APP="$(dirname "$(dirname "$(dirname "$X64_HELPER")")")"
codesign --verify --deep --strict "$HELPER_APP"
echo "[verify-dmg] notarized helper bundle signature verifies"
spctl_out="$(spctl -a -vv "$HELPER_APP" 2>&1 || true)"
echo "$spctl_out" | sed 's/^/[verify-dmg] helper spctl: /'
echo "$spctl_out" | grep -q 'accepted' || { echo "[verify-dmg] helper is not accepted by Gatekeeper" >&2; exit 1; }
echo "$spctl_out" | grep -q 'source=Notarized Developer ID' || { echo "[verify-dmg] helper is not notarized" >&2; exit 1; }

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

# Verify the official helper manifest and version of Computer Use / extra packages inside app.asar.
ASAR="$APP/Contents/Resources/app.asar"
python3 - "$ASAR" "$DESCRIPTOR" "$EXPECTED_VERSION" "$HELPER_BUNDLE_ID" <<'PY'
import json, os, struct, sys

asar, descriptor, expected, helper_bundle = sys.argv[1:5]
with open(asar, 'rb') as f:
    head = f.read(16)
    hsize = struct.unpack('<I', head[4:8])[0]
    body = head + f.read(hsize)
root, _ = json.JSONDecoder().raw_decode(body[16:].decode('utf-8'))
base = 8 + hsize

def walk(node, prefix=''):
    for name, entry in node.get('files', {}).items():
        path = prefix + '/' + name
        if 'files' in entry:
            yield from walk(entry, path)
        else:
            yield path, entry

entries = dict(walk(root))

def read_text(path):
    entry = entries.get(path)
    if entry is None or 'offset' not in entry:
        return None
    with open(asar, 'rb') as f:
        f.seek(base + int(entry['offset']))
        return f.read(entry['size']).decode('utf-8')

def fail(msg):
    print('[verify-dmg] ' + msg, file=sys.stderr)
    raise SystemExit(1)

helper_json = read_text('/dsh/node_modules/@deepseek-ai/dsh-cua-macos/cua-helper.json')
if helper_json is None:
    fail('cua-helper.json missing from app.asar')
manifest = json.loads(helper_json)
if manifest.get('version') != expected:
    fail('cua-helper.json version mismatch: %s (expected %s)' % (manifest.get('version'), expected))
if manifest.get('teamId') != 'NAN929V4UM':
    fail('cua-helper.json teamId mismatch: %s' % manifest.get('teamId'))
x64_receipt = [a['bundle'] for a in manifest.get('applications', []) if a.get('architecture') == 'x64']
if x64_receipt != [helper_bundle]:
    fail('cua-helper.json x64 bundle %s != current.json %s' % (x64_receipt, helper_bundle))
print('[verify-dmg] helper manifest: version=%s teamId=%s sourceDigest=%s' % (
    manifest['version'], manifest['teamId'], manifest.get('sourceDigest')))

runtime_json = read_text('/dsh/desktop-runtime.json')
if runtime_json is None and os.path.isfile(descriptor):
    with open(descriptor, encoding='utf-8') as f:
        runtime_json = f.read()
if runtime_json is None:
    fail('desktop-runtime.json missing')
runtime = json.loads(runtime_json)
if runtime.get('release', {}).get('version') != expected:
    fail('desktop-runtime.json release version mismatch')
print('[verify-dmg] runtime descriptor: version=%s files=%d sharedPackages=%d' % (
    runtime['release']['version'], len(runtime.get('files', [])), len(runtime.get('sharedPackages', []))))

for pkg in ('dsh-cua-macos', 'dsh-cua-mcp', 'dsh-cua-animations', 'dsh-desktop-host'):
    raw = read_text('/dsh/node_modules/@deepseek-ai/%s/package.json' % pkg)
    if raw is None:
        fail('missing @deepseek-ai/%s in app.asar' % pkg)
    ver = json.loads(raw).get('version')
    if ver != expected:
        fail('@deepseek-ai/%s version %s != %s' % (pkg, ver, expected))
print('[verify-dmg] CUA/desktop-host packages in app.asar: %s' % expected)
PY

UNPACKED="$APP/Contents/Resources/app.asar.unpacked/dsh/node_modules"
for pkg in sherpa-onnx-darwin-x64 @vscode/ripgrep-darwin-x64 node-pty pako brotli \
           @deepseek-ai/libreoffice-kit @deepseek-ai/libreoffice-kit-darwin-x64; do
  test -e "$UNPACKED/$pkg" || { echo "[verify-dmg] missing unpacked extra package: $pkg" >&2; exit 1; }
done
echo "[verify-dmg] unpacked extra native packages present"

# Built-in CLI version (uses Electron's Node runtime inside the bundle).
cli_version="$("$APP/Contents/Resources/runtime/cli/bin/dsh" --version 2>/dev/null | head -1 || true)"
echo "[verify-dmg] bundled CLI version: $cli_version"
test "$cli_version" = "$EXPECTED_VERSION" || { echo "[verify-dmg] bundled CLI version mismatch" >&2; exit 1; }

echo "[verify-dmg] OK"
