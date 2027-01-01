#!/usr/bin/env bash
# 本地出未签名 IPA：brew install xcodegen 后直接跑这个脚本
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "缺少 xcodegen，请先执行：brew install xcodegen"
  exit 1
fi

if [ ! -d vendor/ffmpeg/device/lib ] || [ ! -d vendor/ffmpeg/simulator/lib ]; then
  echo "== 编译 FFmpeg（首次约 3-6 分钟）"
  bash scripts/build-ffmpeg-ios.sh
fi

echo "== 生成 Xcode 工程"
xcodegen generate

echo "== 编译 Release（不签名）"
xcodebuild \
  -project SamePlayer.xcodeproj \
  -scheme SamePlayer \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build

APP="build/Build/Products/Release-iphoneos/SamePlayer.app"
rm -rf Payload SamePlayer-unsigned.ipa
mkdir -p Payload
cp -R "$APP" Payload/
zip -qry SamePlayer-unsigned.ipa Payload
rm -rf Payload
echo "== 完成：$(pwd)/SamePlayer-unsigned.ipa"
