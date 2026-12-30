import Foundation
import AVFoundation
import CoreMedia
import UIKit

/// RTMP / RTSP / UDP 等非文件流播放管线：
/// FFmpeg 解封装 → H.264 交给 VideoToolbox 硬解 → AVSampleBufferDisplayLayer 直接渲染（零拷贝），
/// 音频 AAC 交给 FFmpeg 解码后送 AVAudioEngine。对应原版 demux → video_dec → VideoToolbox 的结构。
final class PXFMPipeline {

    enum Event {
        case ready(duration: Double, size: CGSize, live: Bool)
        case position(Double)
        case buffering(Bool)
        case playing(Bool)
        case failed(String)
        case ended
    }

    var onEvent: ((Event) -> Void)?

    let displayLayer = AVSampleBufferDisplayLayer()

    private let queue = DispatchQueue(label: "com.sameplayer.fm.pipeline", qos: .userInitiated)
    private var ctx: UnsafeMutablePointer<AVFormatContext>?
    private var videoIndex: Int32 = -1
    private var audioIndex: Int32 = -1
    private var videoDecoder: PXFMVideoDecoder?
    private var videoFormat: CMFormatDescription?
    private var audioContext: UnsafeMutablePointer<AVCodecContext>?
    private var audioFrame: UnsafeMutablePointer<AVFrame>?
    private var audioOut: PXFMAudioOutput?
    private var hasAudio = false

    private var running = false
    private var paused = false
    private var videoTimebase: Double = 0
    private var audioTimebase: Double = 0
    private var basePts: Double = -1
    private var seekOffset: Double = 0
    private var lastReported: Double = -100
    private var lastPosition: Double = 0
    private(set) var duration: Double = 0
    private(set) var isLive = false
    private(set) var videoSize: CGSize = .zero

    private var retryAllowed = true
    private var loggedFirstFrame = false
    private var interruptDeadline: UnsafeMutablePointer<Double>?

    init() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
    }

    // MARK: - 对外控制

    func open(url: String, headers: [String: String] = [:]) {
        queue.async { [weak self] in
            guard let self else { return }
            self.teardown()
            self.running = true
            self.paused = false
            self.retryAllowed = true
            self.loggedFirstFrame = false
            self.start(url: url, headers: headers)
        }
    }

    func play() {
        paused = false
        queue.async { [weak self] in
            guard let self else { return }
            self.audioOut?.play()
            self.emit(.playing(true))
        }
    }

    func pause() {
        paused = true
        queue.async { [weak self] in
            guard let self else { return }
            self.audioOut?.pause()
            self.emit(.playing(false))
        }
    }

    func stop() {
        running = false
        paused = false
        queue.async { [weak self] in
            self?.teardown()
        }
    }

    func seek(to seconds: Double) {
        queue.async { [weak self] in
            guard let self, let ctx = self.ctx, self.videoIndex >= 0, self.duration > 0 else { return }
            let target = max(0, min(seconds, self.duration))
            let ts = Int64(target / max(self.videoTimebase, 0.000001))
            av_seek_frame(ctx, self.videoIndex, ts, AVSEEK_FLAG_BACKWARD)
            if let audioContext = self.audioContext { avcodec_flush_buffers(audioContext) }
            self.videoDecoder?.flush()
            self.basePts = -1
            self.seekOffset = target
            self.audioOut?.stop()
            self.audioOut?.play()
            DispatchQueue.main.async {
                self.displayLayer.flushAndRemoveImage()
            }
            self.lastPosition = target
            self.emit(.position(target))
        }
    }

    func setGravity(_ gravity: AVLayerVideoGravity) {
        DispatchQueue.main.async {
            self.displayLayer.videoGravity = gravity
        }
    }

    // MARK: - 打开

    private func start(url: String, headers: [String: String]) {
        avformat_network_init()
        PXLog.shared.append("PXFM 打开：\(url)")

        var options: OpaquePointer?
        let scheme = URL(string: url)?.scheme?.lowercased() ?? ""
        if scheme.hasPrefix("rtsp") {
            av_dict_set(&options, "rtsp_transport", "tcp", 0)
            av_dict_set(&options, "stimeout", "8000000", 0)
        }
        av_dict_set(&options, "timeout", "10000000", 0)
        av_dict_set(&options, "buffer_size", "1048576", 0)
        if !headers.isEmpty {
            let headerString = headers.map { "\($0.key): \($0.value)" }.joined(separator: "\r\n") + "\r\n"
            av_dict_set(&options, "headers", headerString, 0)
        }

        emit(.buffering(true))

        guard let allocated = avformat_alloc_context() else {
            emit(.failed("内存不足"))
            running = false
            return
        }
        let deadline = UnsafeMutablePointer<Double>.allocate(capacity: 1)
        deadline.pointee = CFAbsoluteTimeGetCurrent() + 12
        interruptDeadline = deadline
        allocated.pointee.interrupt_callback = AVIOInterruptCB(callback: { opaque in
            guard let opaque else { return 0 }
            let value = opaque.assumingMemoryBound(to: Double.self).pointee
            return CFAbsoluteTimeGetCurrent() > value ? 1 : 0
        }, opaque: UnsafeMutableRawPointer(deadline))

        var contextPointer: UnsafeMutablePointer<AVFormatContext>? = allocated
        let openStatus = avformat_open_input(&contextPointer, url, nil, &options)
        av_dict_free(&options)
        guard openStatus >= 0, let opened = contextPointer else {
            PXLog.shared.append("PXFM 连接失败：\(PXFF.text(openStatus))")
            emit(.failed("无法连接：\(PXFF.text(openStatus))"))
            running = false
            return
        }
        ctx = opened

        deadline.pointee = CFAbsoluteTimeGetCurrent() + 12
        let infoStatus = avformat_find_stream_info(opened, nil)
        guard infoStatus >= 0 else {
            emit(.failed("读取流信息失败：\(PXFF.text(infoStatus))"))
            teardown()
            return
        }

        PXLog.shared.append("PXFM 流信息：共 \(opened.pointee.nb_streams) 轨")
        let videoStream = av_find_best_stream(opened, AVMEDIA_TYPE_VIDEO, -1, -1, nil, 0)
        let audioStream = av_find_best_stream(opened, AVMEDIA_TYPE_AUDIO, -1, -1, nil, 0)
        videoIndex = videoStream
        audioIndex = audioStream

        guard videoIndex >= 0, let streamPointer = opened.pointee.streams[Int(videoIndex)] else {
            emit(.failed("该流里没有视频轨"))
            teardown()
            return
        }
        videoTimebase = av_q2d(streamPointer.pointee.time_base)
        guard let codecpar = streamPointer.pointee.codecpar else {
            emit(.failed("视频参数缺失"))
            teardown()
            return
        }

        guard codecpar.pointee.codec_id == AV_CODEC_ID_H264 else {
            emit(.failed("暂只支持 H.264 的 RTMP/RTSP 流"))
            teardown()
            return
        }

        let extradata = PXFF.data(codecpar.pointee.extradata, size: codecpar.pointee.extradata_size)
        PXLog.shared.append("PXFM 视频：\(codecpar.pointee.width)x\(codecpar.pointee.height) extradata=\(extradata?.count ?? 0)B")
        let decoder = PXFMVideoDecoder()
        guard decoder.prepare(extradata: extradata, onFrame: { [weak self] buffer, pts in
            self?.handleDecodedFrame(buffer, pts: pts)
        }) else {
            emit(.failed("构建 H.264 解码器失败（缺少 SPS/PPS）"))
            teardown()
            return
        }
        videoDecoder = decoder
        videoSize = CGSize(width: CGFloat(decoder.width), height: CGFloat(decoder.height))
        PXLog.shared.append("PXFM VideoToolbox 会话就绪：\(decoder.width)x\(decoder.height)")

        // 时长为 0 或不可知视为直播流
        let rawDuration = opened.pointee.duration
        duration = rawDuration > 0 ? Double(rawDuration) / Double(AV_TIME_BASE) : 0
        isLive = duration <= 0

        prepareAudio(openContext: opened, index: audioStream)

        // 读流阶段不再受打开超时限制（直播可能长时间没有新包）
        deadline.pointee = CFAbsoluteTimeGetCurrent() + 86_400
        emit(.ready(duration: duration, size: videoSize, live: isLive))
        emit(.buffering(false))
        emit(.playing(!paused))

        readLoop()
    }

    private func prepareAudio(openContext: UnsafeMutablePointer<AVFormatContext>, index: Int32) {
        guard index >= 0,
              let streamPointer = openContext.pointee.streams[Int(index)],
              let codecpar = streamPointer.pointee.codecpar,
              let codec = avcodec_find_decoder(codecpar.pointee.codec_id) else {
            hasAudio = false
            return
        }
        audioTimebase = av_q2d(streamPointer.pointee.time_base)
        guard let context = avcodec_alloc_context3(codec) else {
            hasAudio = false
            return
        }
        guard avcodec_parameters_to_context(context, codecpar) >= 0,
              avcodec_open2(context, codec, nil) >= 0 else {
            avcodec_free_context(&audioContext)
            hasAudio = false
            return
        }
        audioContext = context
        audioFrame = av_frame_alloc()

        let sampleRate = Double(context.pointee.sample_rate)
        let channels = Int(context.pointee.ch_layout.nb_channels)
        let output = PXFMAudioOutput()
        hasAudio = output.configure(sampleRate: sampleRate, channels: channels)
        audioOut = output
    }

    // MARK: - 读取循环

    private func readLoop() {
        var consecutiveMisses = 0
        var stallSince = Date()
        var stallLogged = false
        var packetCount = 0
        var lastBeat = Date()

        while running {
            if paused {
                usleep(20_000)
                continue
            }
            if displayLayer.isReadyForMoreMediaData {
                stallSince = Date()
            } else if Date().timeIntervalSince(stallSince) < 1.5 {
                usleep(5_000)
                continue
            } else if !stallLogged {
                stallLogged = true
                PXLog.shared.append("PXFM 显示层长时间未就绪（status=\(displayLayer.status.rawValue) attached=\(displayLayer.superlayer != nil)），继续读取并丢弃显示")
            }
            guard let ctx else { break }

            var packet = AVPacket()
            let status = av_read_frame(ctx, &packet)
            if status < 0 {
                if status == -541478725 { // AVERROR_EOF
                    emit(.ended)
                    break
                }
                consecutiveMisses += 1
                if consecutiveMisses > 3 {
                    if isLive, retryAllowed {
                        retryAllowed = false
                        emit(.buffering(true))
                        usleep(1_000_000)
                        teardown()
                        continue
                    }
                    emit(.failed("拉流中断：\(PXFF.text(status))"))
                    break
                }
                usleep(300_000)
                continue
            }
            consecutiveMisses = 0

            if packet.stream_index == videoIndex {
                handleVideoPacket(&packet)
            } else if packet.stream_index == audioIndex {
                handleAudioPacket(&packet)
            }
            packetCount += 1
            if Date().timeIntervalSince(lastBeat) > 3 {
                lastBeat = Date()
                PXLog.shared.append("PXFM 已读 \(packetCount) 包，位置 \(String(format: "%.1f", lastPosition))s，\(videoDecoder?.stats ?? "")")
            }
            av_packet_unref(&packet)
        }
    }

    private func handleVideoPacket(_ packet: inout AVPacket) {
        guard let decoder = videoDecoder, let data = PXFF.data(packet.data, size: packet.size) else { return }
        let rawPts = packet.pts == Int64.min ? packet.dts : packet.pts
        guard rawPts != Int64.min else { return }
        let seconds = Double(rawPts) * videoTimebase

        if basePts < 0 {
            basePts = seconds
        }
        let relative = seconds - basePts + seekOffset
        let pts = CMTime(seconds: max(0, relative), preferredTimescale: 90000)
        let isKey = (packet.flags & 0x0001) != 0
        decoder.decode(payload: data, pts: pts, isKeyframe: isKey)

        if abs(relative - lastPosition) > 0.4 {
            lastPosition = relative
            emit(.position(relative))
        }
    }

    private func handleAudioPacket(_ packet: inout AVPacket) {
        guard hasAudio, let context = audioContext, let frame = audioFrame else { return }
        guard avcodec_send_packet(context, &packet) >= 0 else { return }
        while avcodec_receive_frame(context, frame) >= 0 {
            defer { av_frame_unref(frame) }
            guard frame.pointee.format == AV_SAMPLE_FMT_FLTP.rawValue,
                  frame.pointee.nb_samples > 0 else { continue }
            var planes: [UnsafeMutablePointer<Float>] = []
            let channels = Int(frame.pointee.ch_layout.nb_channels)
            withUnsafeMutablePointer(to: &frame.pointee.data) { tuplePointer in
                let dataPointers = UnsafeMutableRawPointer(tuplePointer)
                    .assumingMemoryBound(to: UnsafeMutablePointer<UInt8>?.self)
                for channel in 0..<min(channels, 2) {
                    guard let raw = dataPointers[channel] else { continue }
                    planes.append(UnsafeMutableRawPointer(raw).assumingMemoryBound(to: Float.self))
                }
            }
            guard !planes.isEmpty else { continue }
            audioOut?.enqueue(planes: planes, frames: Int(frame.pointee.nb_samples))
        }
    }

    // MARK: - 视频输出

    private func handleDecodedFrame(_ buffer: CVImageBuffer, pts: CMTime) {
        guard let description = videoFormat ?? makeFormat(from: buffer) else { return }
        videoFormat = description

        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                                                              imageBuffer: buffer,
                                                              formatDescription: description,
                                                              sampleTiming: &timing,
                                                              sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sample = sampleBuffer else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if !self.loggedFirstFrame {
                self.loggedFirstFrame = true
                PXLog.shared.append("PXFM 首帧显示：\(CMTimeGetSeconds(pts))s，显示层 attached=\(self.displayLayer.superlayer != nil)")
            }
            if self.displayLayer.status == .failed {
                PXLog.shared.append("PXFM 显示层失败：\(String(describing: self.displayLayer.error))")
                self.displayLayer.flushAndRemoveImage()
            }
            self.displayLayer.enqueue(sample)
            if !self.paused {
                self.audioOut?.play()
            }
        }
    }

    private func makeFormat(from buffer: CVImageBuffer) -> CMFormatDescription? {
        var description: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                                                     imageBuffer: buffer,
                                                     formatDescriptionOut: &description)
        return description
    }

    // MARK: - 收尾

    private func teardown() {
        running = false
        videoDecoder?.reset()
        videoDecoder = nil
        videoFormat = nil
        if audioContext != nil { avcodec_free_context(&audioContext) }
        if audioFrame != nil { av_frame_free(&audioFrame) }
        audioOut?.stop()
        audioOut = nil
        hasAudio = false
        if ctx != nil { avformat_close_input(&ctx) }
        ctx = nil
        if let interruptDeadline {
            interruptDeadline.deallocate()
            self.interruptDeadline = nil
        }
        videoIndex = -1
        audioIndex = -1
        DispatchQueue.main.async { [weak self] in
            self?.displayLayer.flushAndRemoveImage()
        }
    }

    private func emit(_ event: Event) {
        guard let onEvent else { return }
        DispatchQueue.main.async {
            onEvent(event)
        }
    }
}
