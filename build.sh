#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1 || ! xcrun --find clang >/dev/null 2>&1; then
  echo "请先运行 xcode-select --install 安装 Apple 命令行工具，再重新构建。" >&2
  exit 1
fi

# Only use the reviewed files in this checkout. Building never fetches packages.
for resource in Preview/{index.html,style.css,preview.js,purify.min.js,marked.umd.js,katex.min.js,katex.min.css,auto-render.min.js,fonts/KaTeX_Main-Regular.woff2} Licenses/{DOMPurify,Marked,KaTeX}.txt; do
  if [[ ! -s "Resources/$resource" ]]; then
    echo "缺少 Resources/$resource，请恢复完整的仓库文件后重试。" >&2
    exit 1
  fi
done

APP="$PWD/build/JSONScope.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
clang -O3 -arch arm64 -mmacosx-version-min=13.0 -c Sources/JSONIndex.c -o build/JSONIndex.o
if [ ! -f Resources/AppIcon.icns ]; then
  swift make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi
swiftc -O -target arm64-apple-macosx13.0 -swift-version 5 -import-objc-header Sources/JSONIndex.h Sources/*.swift build/JSONIndex.o -framework Cocoa -framework WebKit -o "$APP/Contents/MacOS/JSONScope"
cp -R Resources/. "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "$APP"
