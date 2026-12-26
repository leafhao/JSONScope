#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="JSONScope-$version-universal.dmg"
mkdir -p build
work=$(mktemp -d "$PWD/build/dmg.XXXXXX")
trap 'rm -rf "$work"' EXIT

# Keep intermediate object files and previous builds outside the image.
BUILD_DIR="$work/bin" ./build.sh --universal
mkdir "$work/volume"
mv "$work/bin/JSONScope.app" "$work/volume/"
ln -s /Applications "$work/volume/Applications"
app="$work/volume/JSONScope.app"
codesign --verify --strict --all-architectures "$app"
"$app/Contents/MacOS/JSONScope" --self-test

hdiutil create -quiet -fs HFS+ -format UDZO -volname "JSONScope $version" \
  -srcfolder "$work/volume" "$work/$name"
hdiutil verify -quiet "$work/$name"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
mv "$work/$name" "$work/$name.sha256" build/
echo "build/$name"
cat "build/$name.sha256"
