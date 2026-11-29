#!/bin/sh
# Print the CHANGELOG section for a version. With --release, also fail while it's still Unreleased.
set -eu

release=0
if [ "${1:-}" = --release ]; then
  release=1
  shift
fi
version="${1:?usage: release-notes.sh [--release] <version>}"
changelog="${CHANGELOG:-$(dirname "$0")/../CHANGELOG.md}"

heading="$(grep -m 1 "^## \[$version\] - " "$changelog" || true)"
[ -n "$heading" ] || { echo "no CHANGELOG section for $version" >&2; exit 1; }
if [ "$release" -eq 1 ]; then
  case "$heading" in
    *" - Unreleased") echo "CHANGELOG section for $version is still Unreleased, add the date" >&2; exit 1 ;;
  esac
fi

awk -v h="$heading" '
  $0 == h { on = 1; next }
  on && /^## \[/ { exit }
  on { print }
' "$changelog" | sed -e '/./,$!d'
