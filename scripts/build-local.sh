#!/usr/bin/env bash
# One-shot local reproduction of the GitHub Actions macOS x64 unsigned DMG build.
#
# Requirements on the build host:
#   - Intel Mac (or Apple Silicon running the whole script under Rosetta)
#   - macOS with Xcode Command Line Tools (clang + Swift 6)
#   - Node.js 24.24.0 (satisfies ^24.22.3 || >=26.13.1) and pnpm 11.28.5 on PATH
#   - ~12 GB free disk space and a working network connection
#
# Usage: scripts/build-local.sh
# Environment overrides: DSH_TAG (default dsh-v0.4.1-alpha.2), DSH_REPO, WORK_DIR,
#   NPM_REGISTRY, PNPM_REGISTRY, CUA_PKG_VERSION, EXPECTED_VERSION
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DSH_TAG="${DSH_TAG:-dsh-v0.4.1-alpha.2}"
VERSION="${DSH_TAG#dsh-v}"
export CUA_PKG_VERSION="${CUA_PKG_VERSION:-$VERSION}"
export EXPECTED_VERSION="${EXPECTED_VERSION:-$VERSION}"
DSH_REPO="${DSH_REPO:-https://github.com/deepseek-ai/deepseek-harness.git}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/.work}"
SRC_DIR="$WORK_DIR/dsh-src"
DIST_DIR="$WORK_DIR/dist"
HELPER_ARTIFACT="$WORK_DIR/cua-helper-artifact"

echo "== host =="
sw_vers
uname -m
node -v
pnpm -v
xcode-select -p
swift --version | head -1

mkdir -p "$WORK_DIR" "$DIST_DIR"

if [ ! -d "$SRC_DIR/.git" ]; then
  echo "== cloning $DSH_REPO @ $DSH_TAG =="
  git clone --depth 1 --branch "$DSH_TAG" "$DSH_REPO" "$SRC_DIR"
else
  echo "== reusing existing checkout $SRC_DIR =="
  git -C "$SRC_DIR" rev-parse HEAD
fi

cd "$SRC_DIR"
echo "== installing workspace dependencies =="
pnpm install --frozen-lockfile --reporter=append-only ${PNPM_REGISTRY:+--registry="$PNPM_REGISTRY"}

echo "== staging notarized Computer Use helper =="
NPM_REGISTRY="${NPM_REGISTRY:-https://registry.npmjs.org}" \
  bash "$REPO_ROOT/scripts/fetch-cua-helper.sh" "$HELPER_ARTIFACT" "$SRC_DIR"

echo "== patching pack ignore rules =="
bash "$REPO_ROOT/scripts/patch-for-unsigned-pack.sh" "$SRC_DIR"

echo "== building unsigned macOS x64 DMG (this takes 30-90+ minutes) =="
CI=1 pnpm run package:desktop:mac:x64:unsigned

ART_DIR="$SRC_DIR/apps/desktop/.desktop-build/targets/mac-x64/unsigned-artifacts"
DMG="$ART_DIR/deepseek-harness-${VERSION}-mac-x64-unsigned.dmg"
test -f "$DMG" || { echo "DMG not found at $DMG" >&2; exit 1; }

cp "$DMG" "$DIST_DIR/"
ditto -c -k --keepParent "$ART_DIR/mac/DeepSeek Harness.app" \
  "$DIST_DIR/DeepSeek-Harness-${VERSION}-mac-x64-unsigned-app.zip"
(cd "$DIST_DIR" && shasum -a 256 *.dmg *.zip > SHA256SUMS.txt)

bash "$REPO_ROOT/scripts/verify-dmg.sh" "$DIST_DIR/$(basename "$DMG")"

echo "== done =="
ls -lh "$DIST_DIR"
cat "$DIST_DIR/SHA256SUMS.txt"
