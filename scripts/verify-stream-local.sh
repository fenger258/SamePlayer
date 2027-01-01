#!/usr/bin/env bash
# 本地验证 RTSP / RTMP 播放：起 mediamtx + ffmpeg 推流，模拟器里拉起 App 并截图
# 依赖：brew install ffmpeg mediamtx xcodegen
set -uo pipefail
cd "$(dirname "$0")/.."

CLIP=/tmp/sameplayer-live.mp4
LOG=build-out/stream-check
mkdir -p "$LOG"

command -v mediamtx >/dev/null 2>&1 || { echo "请先 brew install mediamtx"; exit 1; }
command -v ffmpeg >/dev/null 2>&1 || { echo "请先 brew install ffmpeg"; exit 1; }

if [ ! -f "$CLIP" ]; then
  echo "== 生成测试片源"
  ffmpeg -y -f lavfi -i "testsrc2=size=640x360:rate=25" -f lavfi -i "sine=frequency=440:sample_rate=44100" \
    -t 20 -c:v libx264 -preset ultrafast -tune zerolatency -g 25 -pix_fmt yuv420p \
    -c:a aac -b:a 96k -shortest "$CLIP" >/dev/null 2>&1
fi

cleanup() {
  [ -n "${PUSH_PID:-}" ] && kill "$PUSH_PID" 2>/dev/null
  [ -n "${MTX_PID:-}" ] && kill "$MTX_PID" 2>/dev/null
}
trap cleanup EXIT

echo "== 启动 mediamtx"
mediamtx >"$LOG/mediamtx.log" 2>&1 &
MTX_PID=$!
sleep 2

echo "== 推流到 mediamtx（RTSP 8554 / RTMP 1935）"
ffmpeg -re -stream_loop -1 -i "$CLIP" -c copy -f rtsp -rtsp_transport tcp rtsp://127.0.0.1:8554/cam \
  >"$LOG/push.log" 2>&1 &
PUSH_PID=$!
sleep 3

UDID=$(xcrun simctl list devices available --json | python3 -c "import sys,json;d=json.load(sys.stdin)['devices'];print([x['udid'] for v in d.values() for x in v if 'iPhone' in x['name']][0])")
echo "== 模拟器 $UDID"
xcrun simctl boot "$UDID" 2>/dev/null || true
open -a Simulator
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true

APP=$(ls -d build/Build/Products/Debug-iphonesimulator/SamePlayer.app 2>/dev/null || true)
if [ -z "$APP" ]; then
  echo "== 未找到模拟器构建，先编译"
  xcodebuild -project SamePlayer.xcodeproj -scheme SamePlayer -configuration Debug \
    -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO build >"$LOG/build.log" 2>&1 || { tail -30 "$LOG/build.log"; exit 1; }
  APP=build/Build/Products/Debug-iphonesimulator/SamePlayer.app
fi

xcrun simctl install "$UDID" "$APP"
xcrun simctl terminate "$UDID" com.sameplayer.app 2>/dev/null

for KIND in rtsp rtmp; do
  URL="rtsp://127.0.0.1:8554/cam"
  [ "$KIND" = "rtmp" ] && URL="rtmp://127.0.0.1:1935/cam"
  echo "== 测试 $KIND $URL"
  xcrun simctl launch "$UDID" com.sameplayer.app -PXStayPortrait -PXAutoPlay "$URL" >/dev/null
  sleep 3
  xcrun simctl io "$UDID" screenshot "$LOG/$KIND-early.png" >/dev/null 2>&1
  sleep 12
  xcrun simctl io "$UDID" screenshot "$LOG/$KIND.png" >/dev/null 2>&1
  CONT=$(xcrun simctl get_app_container "$UDID" com.sameplayer.app data)
  echo "---- 应用日志（$KIND）"
  tail -40 "$CONT/Documents/pxlog.txt" 2>/dev/null
  : > "$CONT/Documents/pxlog.txt"
  xcrun simctl terminate "$UDID" com.sameplayer.app 2>/dev/null
done

echo "== 截图在 $LOG"
