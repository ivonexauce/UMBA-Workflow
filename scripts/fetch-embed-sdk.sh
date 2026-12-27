#!/usr/bin/env bash
# Fetches the Enterprise-licensed Activepieces embed SDK package that the web
# workspace imports at build time. The SDK is not committed to this repository;
# see NOTICE.md for its license terms.
set -euo pipefail

UPSTREAM_REPO="${AP_UPSTREAM_REPO:-https://github.com/activepieces/activepieces.git}"
UPSTREAM_TAG="${AP_UPSTREAM_TAG:-0.95.0}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/packages/ee"
SDK="$DEST/embed-sdk"

if [ -f "$SDK/package.json" ] && [ -f "$DEST/LICENSE" ]; then
  echo "embed-sdk already present at $SDK"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Fetching packages/ee from $UPSTREAM_REPO @ $UPSTREAM_TAG ..."
git clone --quiet --depth 1 --filter=blob:none --sparse \
  --branch "$UPSTREAM_TAG" "$UPSTREAM_REPO" "$TMP/upstream"
# Cone-mode sparse-checkout only accepts directories; the LICENSE is pulled
# separately with `git show` so the SDK package directory is all that is
# checked out on disk.
git -C "$TMP/upstream" sparse-checkout set packages/ee/embed-sdk

mkdir -p "$DEST"
rm -rf "$SDK"
cp -R "$TMP/upstream/packages/ee/embed-sdk" "$SDK"
git -C "$TMP/upstream" show "HEAD:packages/ee/LICENSE" > "$DEST/LICENSE"
echo "Fetched embed-sdk into $SDK"
