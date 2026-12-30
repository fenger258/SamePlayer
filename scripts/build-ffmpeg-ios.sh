#!/bin/bash
# 交叉编译 iOS 版 FFmpeg（LGPL，最小化组件），产出可直接链接的静态库。
# 只保留 RTMP/RTSP/HLS/FLV/MP4 相关解封装 + H.264/AAC 解析，解码交给 VideoToolbox。
set -euo pipefail

VERSION="${FFMPEG_VERSION:-7.1}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/vendor/ffmpeg"
WORK="/tmp/ffmpeg-src"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

if [ -f "$OUT/lib/libavformat.a" ]; then
  echo "== vendor/ffmpeg 已存在，跳过 =="
  exit 0
fi

rm -rf "$WORK"
mkdir -p "$WORK"
echo "== 下载 ffmpeg $VERSION =="
curl -fsSL "https://ffmpeg.org/releases/ffmpeg-${VERSION}.tar.xz" -o /tmp/ffmpeg.tar.xz
tar -xf /tmp/ffmpeg.tar.xz -C "$WORK" --strip-components=1

# 新版 iOS SDK 已在 CoreMedia 里定义了 HEVC/VP9/AV1 的 codec type，
# ffmpeg 头文件里的同名枚举会冲突，直接删掉这几行（引用仍解析到 SDK 常量）。
if [ -f "$WORK/libavcodec/videotoolbox.c" ]; then
  sed -i '' -e "/^enum { kCMVideoCodecType_/d" "$WORK/libavcodec/videotoolbox.c"
fi

CONFIG_FLAGS=(
  --disable-shared --enable-static
  --disable-programs --disable-doc --disable-debug --disable-asm
  --disable-gpl --disable-nonfree --disable-iconv
  --enable-pic --enable-network --enable-small
  --disable-everything
  --enable-protocol=file,http,tcp,udp,rtmp,rtsp,rtp,srtp,crypto,data
  --enable-demuxer=flv,live_flv,rtmp,rtsp,sdp,mov,matroska,mpegts,h264,aac,mp3,hls
  --enable-decoder=aac,mp3,pcm_s16le
  --enable-parser=h264,aac,mpegaudio,flv
  --enable-bsf=h264_mp4toannexb,aac_adtstoasc
  --enable-swresample
)

build() {
  local sdk="$1" tag="$2" minver="$3"
  local sysroot cc prefix
  sysroot="$(xcrun -sdk "$sdk" --show-sdk-path)"
  cc="$(xcrun -sdk "$sdk" -find clang)"
  prefix="$OUT/$tag"
  echo "== 编译 $tag =="
  make distclean >/dev/null 2>&1 || true
  ./configure \
    --prefix="$prefix" \
    --target-os=darwin --arch=arm64 --cpu=apple-a12 \
    --cc="$cc" --cxx="$(xcrun -sdk "$sdk" -find clang++)" \
    --enable-cross-compile --sysroot="$sysroot" \
    --extra-cflags="-arch arm64 -mios-version-min=$minver -fembed-bitcode-marker" \
    --extra-ldflags="-arch arm64 -mios-version-min=$minver" \
    "${CONFIG_FLAGS[@]}" >/tmp/configure-$tag.log 2>&1 || { tail -40 /tmp/configure-$tag.log; exit 1; }
  make -j"$JOBS" >/tmp/make-$tag.log 2>&1 || { tail -60 /tmp/make-$tag.log; exit 1; }
  make install >/tmp/install-$tag.log 2>&1
}

cd "$WORK"
build iphoneos device 16.0
build iphonesimulator simulator 16.0

echo "== 合成通用静态库 =="
mkdir -p "$OUT/lib"
for lib in libavformat libavcodec libavutil libswresample; do
  lipo -create "$OUT/device/lib/$lib.a" "$OUT/simulator/lib/$lib.a" -output "$OUT/lib/$lib.a"
done
# 合并头文件（两个 SDK 头文件一致，取 device 目录）
rm -rf "$OUT/include"
cp -R "$OUT/device/include" "$OUT/include"

echo "== 完成 =="
lipo -info "$OUT/lib/libavformat.a"
du -sh "$OUT/lib" "$OUT/include"
