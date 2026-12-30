import Foundation
import AVFoundation
import UIKit
import CoreImage

enum PXCapture {
    static let context = CIContext(options: nil)

    static func image(from buffer: CVPixelBuffer) -> UIImage? {
        let ciImage = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    @discardableResult
    static func save(image: UIImage, to directory: URL) -> URL? {
        guard let data = image.pngData() else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "shot-\(formatter.string(from: Date())).png"
        let url = directory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            PXHUDCenter.shared.show(.success, "截图已保存到媒体库")
            PXLibraryStore.shared.reload()
            return url
        } catch {
            PXHUDCenter.shared.show(.error, "截图保存失败")
            return nil
        }
    }

    static func saveToAlbum(_ url: URL) {
        guard let image = UIImage(contentsOfFile: url.path) else { return }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
    }
}

/// 录像：从播放器的视频输出逐帧抓取，用 AVAssetWriter 编码成 mp4。
/// 说明：只写入视频轨，音轨需要额外的音频 tap，当前版本未包含。
final class PXRecorder {
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var timer: Timer?
    private var outputURL: URL?
    private weak var videoOutput: AVPlayerItemVideoOutput?
    private var startHostTime: CFTimeInterval = 0
    private(set) var isRunning = false

    func start(output: AVPlayerItemVideoOutput) -> Bool {
        guard !isRunning else { return false }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = PXConfig.Directory.recordings.appendingPathComponent("record-\(formatter.string(from: Date())).mp4")
        outputURL = url
        videoOutput = output
        startHostTime = CACurrentMediaTime()
        isRunning = true

        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        return true
    }

    @discardableResult
    func stop() -> URL? {
        guard isRunning else { return nil }
        isRunning = false
        timer?.invalidate()
        timer = nil

        guard let writer, let input else {
            return nil
        }
        let url = outputURL
        input.markAsFinished()
        writer.finishWriting {
            PXLog.shared.append("录像写入完成：\(url?.lastPathComponent ?? "-")")
            DispatchQueue.main.async {
                PXLibraryStore.shared.reload()
            }
        }
        self.writer = nil
        self.input = nil
        self.adaptor = nil
        return url
    }

    private func tick() {
        guard isRunning, let output = videoOutput else { return }
        let hostTime = CACurrentMediaTime()
        let itemTime = output.itemTime(forHostTime: hostTime)
        guard output.hasNewPixelBuffer(forItemTime: itemTime),
              let buffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) else { return }

        if writer == nil {
            guard prepareWriter(with: buffer) else { return }
        }
        guard let writer, let input, let adaptor, writer.status == .writing else { return }
        guard input.isReadyForMoreMediaData else { return }

        let pts = CMTime(seconds: hostTime - startHostTime, preferredTimescale: 600)
        adaptor.append(buffer, withPresentationTime: pts)
    }

    private func prepareWriter(with buffer: CVPixelBuffer) -> Bool {
        guard let url = outputURL else { return false }
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 4_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 60
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true

        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
                                                           sourcePixelBufferAttributes: attributes)
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
        self.input = input
        self.adaptor = adaptor
        return true
    }
}
