#!/usr/bin/env bash
# 无需任何苹果设备的自测脚本：在一台 macOS 机器上跑（Codemagic / 云 Mac / 任意 Mac）
# 作用：起 mediamtx + ffmpeg 推流 → 模拟器里拉起播放器 → 截图 + 打印 PXFM 日志 → 判定是否出画面
# 依赖：brew install ffmpeg mediamtx xcodegen
set -uo pipefail
cd "$(dirname "$0")/.."

CLIP=/tmp/sameplayer-live.mp4
LOG=build-out/stream-check
mkdir -p "$LOG"
RESULT=0

for bin in mediamtx ffmpeg; do
  command -v "$bin" >/dev/null 2>&1 || { echo "缺少 $bin，请先 brew install $bin"; exit 1; }
done

if [ ! -f "$CLIP" ]; then
  echo "== 生成测试片源"
  ffmpeg -y -f lavfi -i "testsrc2=size=640x360:rate=25" -f lavfi -i "sine=frequency=440:sample_rate=44100" \
    -t 20 -c:v libx264 -preset ultrafast -tune zerolatency -g 25 -pix_fmt yuv420p \
    -c:a aac -b:a 96k -shortest "$CLIP" >/dev/null 2>&1 || { echo "生成片源失败"; exit 1; }
fi

cleanup() {
  [ -n "${PUSH_PID:-}" ] && kill "$PUSH_PID" 2>/dev/null
  [ -n "${MTX_PID:-}" ] && kill "$MTX_PID" 2>/dev/null
  [ "${KEEP_SIM:-0}" != "1" ] && xcrun simctl shutdown "$UDID" 2>/dev/null
}
trap cleanup EXIT

echo "== 启动 mediamtx（RTSP 8554 / RTMP 1935）"
mediamtx >"$LOG/mediamtx.log" 2>&1 &
MTX_PID=$!
sleep 3

echo "== 推流"
ffmpeg -re -stream_loop -1 -i "$CLIP" -c copy -f rtsp -rtsp_transport tcp rtsp://127.0.0.1:8554/cam \
  >"$LOG/push.log" 2>&1 &
PUSH_PID=$!
sleep 3

UDID=$(xcrun simctl list devices available --json | python3 -c "import sys,json;d=json.load(sys.stdin)['devices'];print([x['udid'] for v in d.values() for x in v if 'iPhone' in x['name']][0])")
echo "== 模拟器 $UDID"
xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
open -a Simulator >/dev/null 2>&1 || true
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true

APP=build/Build/Products/Debug-iphonesimulator/SamePlayer.app
if [ ! -d "$APP" ]; then
  echo "== 编译模拟器版本"
  xcodebuild -project SamePlayer.xcodeproj -scheme SamePlayer -configuration Debug \
    -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO build >"$LOG/build.log" 2>&1
  if [ ! -d "$APP" ]; then
    echo "编译失败，见 $LOG/build.log"
    tail -40 "$LOG/build.log"
    exit 1
  fi
fi

xcrun simctl install "$UDID" "$APP" || { echo "安装失败"; exit 1; }

for KIND in rtsp rtmp; do
  URL="rtsp://127.0.0.1:8554/cam"
  [ "$KIND" = "rtmp" ] && URL="rtmp://127.0.0.1:1935/cam"
  echo "== 测试 $KIND -> $URL"
  CONT=$(xcrun simctl get_app_container "$UDID" com.sameplayer.app data)
  : > "$CONT/Documents/pxlog.txt" 2>/dev/null
  xcrun simctl terminate "$UDID" com.sameplayer.app >/dev/null 2>&1
  xcrun simctl launch "$UDID" com.sameplayer.app -PXStayPortrait -PXAutoPlay "$URL" >/dev/null
  sleep 3
  xcrun simctl io "$UDID" screenshot "$LOG/$KIND-early.png" >/dev/null 2>&1
  sleep 12
  xcrun simctl io "$UDID" screenshot "$LOG/$KIND.png" >/dev/null 2>&1
  echo "---- 应用日志（$KIND）"
  tail -40 "$CONT/Documents/pxlog.txt" 2>/dev/null
  if grep -qE "软解出首帧|解码成功首帧" "$CONT/Documents/pxlog.txt" 2>/dev/null; then
    echo "== $KIND 判定：PASS（解码器已产出画面帧）"
  else
    echo "== $KIND 判定：FAIL（未产出画面帧）"
    RESULT=1
  fi
  xcrun simctl terminate "$UDID" com.sameplayer.app >/dev/null 2>&1
done

echo "== 截图与日志目录：$LOG"
exit $RESULT
