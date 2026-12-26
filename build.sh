#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

case "${1:-}" in
  "") archs=("$(uname -m)") ;;
  --universal) archs=(arm64 x86_64) ;;
  *) echo "Usage: ./build.sh [--universal]" >&2; exit 2 ;;
esac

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

OUT="${BUILD_DIR:-$PWD/build}"
APP="$OUT/JSONScope.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ ! -f Resources/AppIcon.icns ]; then
  swift make-icon.swift "$OUT/AppIcon.iconset"
  iconutil -c icns "$OUT/AppIcon.iconset" -o Resources/AppIcon.icns
fi
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
binary="$APP/Contents/MacOS/JSONScope"
slices=()
for cpu in "${archs[@]}"; do
  echo "Building JSONScope for $cpu" >&2
  obj="$OUT/JSONIndex-$cpu.o"
  clang -O3 -arch "$cpu" -mmacosx-version-min="$minimum" -c Sources/JSONIndex.c -o "$obj"
  swiftc -O -target "$cpu-apple-macosx$minimum" -swift-version 5 \
    -import-objc-header Sources/JSONIndex.h Sources/*.swift "$obj" \
    -framework Cocoa -framework WebKit -o "$OUT/JSONScope-$cpu"
  slices+=("$OUT/JSONScope-$cpu")
done
if [[ ${#slices[@]} -eq 1 ]]; then
  mv "${slices[0]}" "$binary"
else
  lipo -create "${slices[@]}" -output "$binary"
fi
for cpu in "${archs[@]}"; do lipo -verify_arch "$cpu" "$binary"; done
cp -R Resources/. "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict --all-architectures "$APP"
echo "$APP"
