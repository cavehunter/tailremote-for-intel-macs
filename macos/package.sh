#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

fail() {
    echo "Error: $*" >&2
    exit 1
}

app=${1:-.build/TailRemote.app}
arch=${2:-$(uname -m)}
[[ -d "$app" ]] || fail "app bundle not found: $app"
command -v pkgbuild >/dev/null 2>&1 || fail "pkgbuild is required to create a macOS installer package"

info="$app/Contents/Info.plist"
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$info") \
    || fail "could not read app version from $info"
identifier=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$info") \
    || fail "could not read bundle identifier from $info"
[[ "$identifier" == "com.reddawn.tailremote" ]] || fail "unexpected app bundle identifier: $identifier"

dist="$PWD/dist"
mkdir -p "$dist"
pkg="$dist/TailRemote-${version}-${arch}.pkg"
pkgroot=$(mktemp -d "${TMPDIR:-/tmp}/tailremote-pkg.XXXXXX")
trap 'rm -rf "$pkgroot"' EXIT

mkdir -p "$pkgroot/Applications"
ditto "$app" "$pkgroot/Applications/TailRemote.app"
pkgbuild \
    --root "$pkgroot" \
    --identifier "$identifier" \
    --version "$version" \
    --install-location / \
    "$pkg"

uninstaller="$dist/TailRemote-uninstall.command"
cp uninstall.sh "$uninstaller"
chmod 755 "$uninstaller"
printf 'Created unsigned installer package: %s\n' "$pkg"
printf 'Created uninstaller: %s\n' "$uninstaller"
