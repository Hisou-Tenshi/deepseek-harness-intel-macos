#!/usr/bin/env bash
# Fetch the official notarized Computer Use helper payload from the published npm package
# and stage it into a DeepSeek Harness source checkout with the repository's own staging script.
#
# Usage: fetch-cua-helper.sh <artifact-dir> [source-root]
#   artifact-dir  Directory that receives native/bin + cua-helper.json (will be recreated).
#   source-root   DeepSeek Harness source checkout (default: current directory).
#
# Environment:
#   CUA_PKG_VERSION  Version of @deepseek-ai/dsh-cua-macos (default: the version declared in
#                    <source-root>/packages/computer-use/cua-macos/package.json).
#   NPM_REGISTRY     npm registry origin (default: https://registry.npmjs.org).
set -euo pipefail

ARTIFACT_DIR="${1:?usage: fetch-cua-helper.sh <artifact-dir> [source-root]}"
SOURCE_ROOT="${2:-$PWD}"
SOURCE_ROOT="$(cd "$SOURCE_ROOT" && pwd)"
if [ -z "${CUA_PKG_VERSION:-}" ]; then
  CUA_PKG_VERSION="$(node -p "require('${SOURCE_ROOT}/packages/computer-use/cua-macos/package.json').version")"
fi
PKG_VERSION="$CUA_PKG_VERSION"
REGISTRY="${NPM_REGISTRY:-https://registry.npmjs.org}"
REGISTRY="${REGISTRY%/}"
PKG_NAME="@deepseek-ai/dsh-cua-macos"
TARBALL_URL="${REGISTRY}/${PKG_NAME}/-/dsh-cua-macos-${PKG_VERSION}.tgz"

mkdir -p "$(dirname "$ARTIFACT_DIR")"
ARTIFACT_DIR="$(cd "$(dirname "$ARTIFACT_DIR")" && pwd)/$(basename "$ARTIFACT_DIR")"

work="$(mktemp -d "${TMPDIR:-/tmp}/dsh-cua-helper.XXXXXX")"
trap 'rm -rf "$work"' EXIT

echo "[cua-helper] downloading ${TARBALL_URL}"
curl --fail --location --silent --show-error \
  --retry 5 --retry-delay 3 --retry-all-errors \
  --connect-timeout 30 --max-time 600 \
  --output "$work/dsh-cua-macos.tgz" "$TARBALL_URL"

echo "[cua-helper] tarball sha256: $(shasum -a 256 "$work/dsh-cua-macos.tgz" | awk '{print $1}')"

# The published package carries both notarized helper applications (arm64 + x64) plus the
# producer manifest cua-helper.json. Stage them as an extracted helper artifact.
rm -rf "$ARTIFACT_DIR"
mkdir -p "$ARTIFACT_DIR/native"
tar -xzf "$work/dsh-cua-macos.tgz" -C "$work" \
  package/native/bin \
  package/cua-helper.json
cp -R "$work/package/native/bin" "$ARTIFACT_DIR/native/bin"
cp "$work/package/cua-helper.json" "$ARTIFACT_DIR/cua-helper.json"

for arch in darwin-arm64 darwin-x64; do
  test -f "$ARTIFACT_DIR/native/bin/$arch/current.json" || {
    echo "[cua-helper] missing $arch receipt in published package" >&2
    exit 1
  }
done

echo "[cua-helper] staging into ${SOURCE_ROOT}/packages/computer-use/cua-macos"
cd "$SOURCE_ROOT"
# stage.ts verifies sourceDigest, buildKey-independent receipt, both architectures, and each
# application's content digest (cua-helper.json) before copying anything into the package.
pnpm exec tsx scripts/cua-helper/stage.ts --from "$ARTIFACT_DIR"
echo "[cua-helper] staged OK"
