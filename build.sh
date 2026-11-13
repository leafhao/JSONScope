#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="$PWD/build/JSONScope.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Preview" build
if [ ! -f Resources/Preview/katex.min.js ]; then
  npm ci --ignore-scripts
  cp node_modules/dompurify/dist/purify.min.js Resources/Preview/
  cp node_modules/marked/lib/marked.umd.js Resources/Preview/
  cp node_modules/katex/dist/katex.min.js node_modules/katex/dist/katex.min.css Resources/Preview/
  cp node_modules/katex/dist/contrib/auto-render.min.js Resources/Preview/
  cp -R node_modules/katex/dist/fonts Resources/Preview/
  mkdir -p Resources/Licenses
  cp node_modules/katex/LICENSE Resources/Licenses/KaTeX.txt
  cp node_modules/marked/LICENSE Resources/Licenses/Marked.txt
  cp node_modules/dompurify/LICENSE Resources/Licenses/DOMPurify.txt
fi
cp node_modules/marked/LICENSE Resources/Licenses/Marked.txt
cp node_modules/dompurify/LICENSE Resources/Licenses/DOMPurify.txt
clang -O3 -mmacosx-version-min=13.0 -c Sources/JSONIndex.c -o build/JSONIndex.o
if [ ! -f Resources/AppIcon.icns ]; then
  swift make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi
swiftc -O -target arm64-apple-macosx13.0 -swift-version 5 -import-objc-header Sources/JSONIndex.h Sources/*.swift build/JSONIndex.o -framework Cocoa -framework WebKit -o "$APP/Contents/MacOS/JSONScope"
cp -R Resources/. "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "$APP"
