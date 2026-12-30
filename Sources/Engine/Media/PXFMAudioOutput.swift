import Foundation
import AVFoundation

/// AAC 解码后的 PCM 直接喂给 AVAudioEngine，避免再经过系统播放器。
final class PXFMAudioOutput {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?
    private var attached = false

    func configure(sampleRate: Double, channels: Int) -> Bool {
        let channelCount = AVAudioChannelCount(max(1, min(channels, 2)))
        guard sampleRate > 0,
              let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                      sampleRate: sampleRate,
                                      channels: channelCount,
                                      interleaved: false) else { return false }
        format = fmt
        if !attached {
            engine.attach(player)
            attached = true
        } else {
            engine.disconnectNodeOutput(player)
        }
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        engine.prepare()
        do {
            try engine.start()
            return true
        } catch {
            PXLog.shared.append("音频引擎启动失败: \(error.localizedDescription)")
            return false
        }
    }

    func play() {
        if !engine.isRunning { try? engine.start() }
        if !player.isPlaying { player.play() }
    }

    func pause() {
        player.pause()
    }

    func stop() {
        player.stop()
        engine.pause()
    }

    /// 送入一帧 PCM（非交织 float32）
    func enqueue(planes: [UnsafeMutablePointer<Float>], frames: Int) {
        guard let format, frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard let destination = buffer.floatChannelData else { return }
        let channelCount = Int(format.channelCount)
        for channel in 0..<channelCount {
            let source = planes[min(channel, planes.count - 1)]
            destination[channel].update(from: source, count: frames)
        }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    }
}
