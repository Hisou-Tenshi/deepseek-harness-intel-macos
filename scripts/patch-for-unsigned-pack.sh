#!/usr/bin/env bash
# Make `pnpm pack` keep the staged Computer Use helper in an unsigned local build.
#
# Why this is needed:
#   - packages/computer-use/cua-macos/native/.gitignore contains `bin/`
#   - the repository root .gitignore ignores packages/computer-use/cua-macos/cua-helper.json
# pnpm pack applies these ignore files even though package.json "files" lists both paths, so
# the staged helper silently disappears from the packed tarball (and from the final App).
#
# Usage: patch-for-unsigned-pack.sh [source-root]
set -euo pipefail

SOURCE_ROOT="${1:-$PWD}"
SOURCE_ROOT="$(cd "$SOURCE_ROOT" && pwd)"
PKG="$SOURCE_ROOT/packages/computer-use/cua-macos"

test -f "$PKG/cua-helper.json" || { echo "missing $PKG/cua-helper.json; run fetch-cua-helper.sh first" >&2; exit 1; }
test -f "$PKG/native/bin/darwin-x64/current.json" || { echo "missing staged darwin-x64 helper" >&2; exit 1; }
test -f "$PKG/native/bin/darwin-arm64/current.json" || { echo "missing staged darwin-arm64 helper" >&2; exit 1; }

if [ -f "$PKG/native/.gitignore" ]; then
  mv "$PKG/native/.gitignore" "$PKG/native/.gitignore.bak"
  echo "[pack-patch] moved native/.gitignore -> native/.gitignore.bak (stops ignoring native/bin/)"
fi
# A package-root .npmignore overrides the repository root .gitignore for pnpm pack.
: > "$PKG/.npmignore"
echo "[pack-patch] wrote empty $PKG/.npmignore (overrides root .gitignore for cua-helper.json)"

# Prove the packed tarball now carries the helper before spending time on the full build.
PKG_VERSION="$(node -p "require('${PKG}/package.json').version")"
probe="$(mktemp -d "${TMPDIR:-/tmp}/dsh-pack-probe.XXXXXX")"
trap 'rm -rf "$probe"' EXIT
cd "$SOURCE_ROOT"
pnpm pack --filter @deepseek-ai/dsh-cua-macos --pack-destination "$probe" >/dev/null
tarball="$probe/deepseek-ai-dsh-cua-macos-${PKG_VERSION}.tgz"
if [ -f "$tarball" ]; then
  entries="$(tar -tzf "$tarball" | grep -c 'package/native/bin/' || true)"
  helper="$(tar -tzf "$tarball" | grep -c 'package/cua-helper.json' || true)"
  echo "[pack-patch] probe tarball: native/bin entries=${entries}, cua-helper.json entries=${helper}"
  if [ "$entries" -lt 10 ] || [ "$helper" -ne 1 ]; then
    echo "[pack-patch] packed tarball still lacks the helper; aborting" >&2
    exit 1
  fi
else
  echo "[pack-patch] probe tarball not found in $probe; skipping probe check"
fi
