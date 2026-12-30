import Foundation
import AVFoundation
import CoreVideo

/// FFmpeg 软件解码 H.264 的后备路径。
/// VideoToolbox 不可用时（例如模拟器没有 H264 解码插件，或遇到不支持的码流）
/// 自动降级到 libavcodec 解码，再转成 CVPixelBuffer 交给同一个显示层：
/// 真机优先走「VideoToolbox 零拷贝」的原版管线，模拟器 / 异常码流也能出画面。
final class PXFMSoftwareDecoder {

    private var context: UnsafeMutablePointer<AVCodecContext>?
    private var frame: UnsafeMutablePointer<AVFrame>?
    private var packet: UnsafeMutablePointer<AVPacket>?
    private let onFrame: (CVPixelBuffer, CMTime) -> Void
    private let avcC: Bool
    private var sent = 0
    private var received = 0
    private var loggedDrain = false

    private static let eagain: Int32 = -35

    init?(extradata: Data?, avcC: Bool, onFrame: @escaping (CVPixelBuffer, CMTime) -> Void) {
        self.onFrame = onFrame
        self.avcC = avcC
        guard let codec = avcodec_find_decoder(AV_CODEC_ID_H264) else {
            PXLog.shared.append("PXFM 软解：avcodec_find_decoder(H264) 为空（静态库未包含 h264 解码器）")
            return nil
        }
        guard let ctx = avcodec_alloc_context3(codec) else { return nil }
        if let extra = extradata, !extra.isEmpty {
            let size = extra.count
            if let buffer = av_malloc(size + Int(AV_INPUT_BUFFER_PADDING_SIZE)) {
                extra.withUnsafeBytes { raw in
                    if let base = raw.baseAddress { memcpy(buffer, base, size) }
                }
                ctx.pointee.extradata = buffer.assumingMemoryBound(to: UInt8.self)
                ctx.pointee.extradata_size = Int32(size)
            }
        }
        let openStatus = avcodec_open2(ctx, codec, nil)
        guard openStatus >= 0 else {
            PXLog.shared.append("PXFM 软解：avcodec_open2 失败 \(openStatus)")
            avcodec_free_context(&context)
            return nil
        }
        context = ctx
        frame = av_frame_alloc()
        packet = av_packet_alloc()
        guard frame != nil, packet != nil else { return nil }
    }

    deinit {
        if context != nil { avcodec_close(context) }
        if context != nil { avcodec_free_context(&context) }
        if frame != nil { av_frame_free(&frame) }
        if packet != nil { av_packet_free(&packet) }
    }

    func decode(avcc: Data, annexB: Data, pts: CMTime) {
        let data = avcC ? avcc : annexB
        guard !data.isEmpty else { return }
        pump(data, pts: pts)
    }

    // MARK: - 送包 / 收帧

    private func pump(_ data: Data, pts: CMTime) {
        guard let context, let packetPointer = packet else { return }
        guard av_new_packet(packetPointer, Int32(data.count)) >= 0 else { return }
        data.withUnsafeBytes { raw in
            if let base = raw.baseAddress, let dest = packetPointer.pointee.data {
                memcpy(dest, base, data.count)
            }
        }
        defer { av_packet_unref(packetPointer) }

        var status = avcodec_send_packet(context, packetPointer)
        var retries = 0
        while status == Self.eagain, retries < 30 {
            drain(pts: pts)
            status = avcodec_send_packet(context, packetPointer)
            retries += 1
        }
        sent += 1
        if status < 0, status != Self.eagain, sent <= 5 {
            PXLog.shared.append("PXFM 软解送包失败 status=\(status) 第\(sent)次")
        }
        drain(pts: pts)
    }

    @discardableResult
    private func drain(pts: CMTime) -> Int {
        guard let context, let frame else { return 0 }
        var produced = 0
        while true {
            let status = avcodec_receive_frame(context, frame)
            if status == Self.eagain { break }
            if status < 0 {
                if !loggedDrain {
                    loggedDrain = true
                    PXLog.shared.append("PXFM 软解收帧结束 status=\(status)")
                }
                break
            }
            produced += 1
            received += 1
            if received == 1 {
                PXLog.shared.append("PXFM 软解出首帧：\(frame.pointee.width)x\(frame.pointee.height) fmt=\(frame.pointee.format)")
            }
            if let buffer = makePixelBuffer(from: frame) {
                onFrame(buffer, pts)
            }
            av_frame_unref(frame)
        }
        return produced
    }

    // MARK: - AVFrame(yuv420p) → CVPixelBuffer(NV12 视频范围)

    private func makePixelBuffer(from frame: UnsafeMutablePointer<AVFrame>) -> CVPixelBuffer? {
        let pixelFormat = frame.pointee.format
        guard pixelFormat == AV_PIX_FMT_YUV420P.rawValue || pixelFormat == AV_PIX_FMT_YUVJ420P.rawValue else {
            PXLog.shared.append("PXFM 软解：像素格式 \(pixelFormat) 未处理")
            return nil
        }
        let w = Int(frame.pointee.width)
        let h = Int(frame.pointee.height)
        guard w > 0, h > 0 else { return nil }

        var pixelBuffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attributes as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let buffer = pixelBuffer else {
            PXLog.shared.append("PXFM 软解：CVPixelBufferCreate 失败")
            return nil
        }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let yBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let uvBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else { return nil }
        let yStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let uvStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)

        if let ySrc = frame.pointee.data.0 {
            let line = Int(frame.pointee.linesize.0)
            for row in 0..<h {
                memcpy(yBase + row * yStride, ySrc + row * line, w)
            }
        }
        if let uSrc = frame.pointee.data.1, let vSrc = frame.pointee.data.2 {
            let uLine = Int(frame.pointee.linesize.1)
            let vLine = Int(frame.pointee.linesize.2)
            let halfWidth = w / 2
            let halfHeight = h / 2
            for row in 0..<halfHeight {
                let dest = uvBase.advanced(by: row * uvStride).assumingMemoryBound(to: UInt8.self)
                let uRow = uSrc.advanced(by: row * uLine)
                let vRow = vSrc.advanced(by: row * vLine)
                for column in 0..<halfWidth {
                    dest[column * 2] = uRow[column]
                    dest[column * 2 + 1] = vRow[column]
                }
            }
        }
        return buffer
    }
}
