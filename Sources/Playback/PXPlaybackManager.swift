import Foundation
import AVFoundation
import AVKit
import UIKit
import MediaPlayer

enum PXAspectMode: String, CaseIterable, Identifiable {
    case fit, fill, stretch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: return "适应"
        case .fill: return "填充"
        case .stretch: return "拉伸"
        }
    }

    var gravity: AVLayerVideoGravity {
        switch self {
        case .fit: return .resizeAspect
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        }
    }
}

final class PXPlayerLayerHost: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
    }
}

/// 单实例播放内核：全屏播放、画中画、截图、录像、播放列表都在这里。
final class PXPlaybackManager: NSObject, ObservableObject {
    static let shared = PXPlaybackManager()

    let player = AVPlayer()
    let layerHost = PXPlayerLayerHost()

    @Published var isPresented = false
    @Published var title = ""
    @Published var artwork = ""
    @Published var isPlaying = false
    @Published var isBuffering = false
    @Published var duration: Double = 0
    @Published var position: Double = 0
    @Published var buffered: Double = 0
    @Published var rate: Float = 1
    @Published var aspect: PXAspectMode = .fit
    @Published var isPiPActive = false
    @Published var isLocked = false
    @Published var errorText: String?
    @Published var queue: [PXQueueItem] = []
    @Published var queueIndex: Int = 0
    @Published var isRecording = false
    @Published var recordedSeconds: Double = 0

    private(set) var currentURL: URL?
    private var currentHeaders: [String: String] = [:]
    private var scriptID: String?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var controlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var interruptObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var lastHistorySave: Date = .distantPast
    private var resumePosition: Double = 0

    private var videoOutput: AVPlayerItemVideoOutput?
    private let recorder = PXRecorder()
    private var pipController: AVPictureInPictureController?
    private var pipPossibleObservation: NSKeyValueObservation?

    private override init() {
        super.init()
        player.actionAtItemEnd = .pause
        layerHost.playerLayer.player = player
        layerHost.playerLayer.videoGravity = aspect.gravity
        installObservers()
        observePlayer()
    }

    // MARK: - 打开 / 关闭

    func open(url: URL, title: String, headers: [String: String] = [:], artwork: String = "", scriptID: String? = nil) {
        self.title = title.isEmpty ? url.deletingPathExtension().lastPathComponent : title
        self.artwork = artwork
        self.scriptID = scriptID
        self.currentURL = url
        self.currentHeaders = headers
        self.errorText = nil
        self.duration = 0
        self.position = 0
        self.buffered = 0
        self.isPresented = true

        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: url)
        } else {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }

        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 4
        configureOutput(for: item)

        player.replaceCurrentItem(with: item)
        observe(item: item)
        setupPiPIfNeeded()

        resumePosition = PXSettings.shared.autoResume ? PXHistoryStore.shared.position(for: url.absoluteString) : 0
        if resumePosition > 3 {
            let target = CMTime(seconds: resumePosition, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        player.play()
        applyRate()
        updateNowPlaying()
        PXLog.shared.append("开始播放：\(self.title)")
    }

    func open(item: PXMediaItem, scriptID: String? = nil) {
        guard let url = item.playURL else {
            PXHUDCenter.shared.show(.error, "该条目没有播放地址")
            return
        }
        open(url: url, title: item.name, artwork: item.image, scriptID: scriptID)
    }

    func close() {
        stopRecordingIfNeeded()
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPresented = false
        isPlaying = false
        isBuffering = false
        errorText = nil
        PXNowPlaying.shared.clear()
        PXOrientation.lockPortrait()
        if let url = currentURL, position > 0 {
            PXHistoryStore.shared.updatePosition(address: url.absoluteString, position: position, duration: duration)
        }
    }

    func resume() {
        player.play()
        applyRate()
    }

    func pause() {
        player.pause()
    }

    func toggle() {
        if isPlaying { pause() } else { resume() }
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        position = clamped
    }

    func skip(_ delta: Double) {
        seek(to: position + delta)
    }

    func setRate(_ value: Float) {
        rate = value
        applyRate()
    }

    func setAspect(_ mode: PXAspectMode) {
        aspect = mode
        layerHost.playerLayer.videoGravity = mode.gravity
    }

    func cycleAspect() {
        let all = PXAspectMode.allCases
        guard let index = all.firstIndex(of: aspect) else { return }
        setAspect(all[(index + 1) % all.count])
        PXHUDCenter.shared.show(.info, aspect.title)
    }

    // MARK: - 播放列表

    func setQueue(_ items: [PXQueueItem], startAt index: Int) {
        queue = items
        queueIndex = min(max(index, 0), max(items.count - 1, 0))
        if let item = items[safe: queueIndex] {
            open(url: item.url, title: item.title, headers: item.headers)
        }
    }

    func playNext() {
        guard queueIndex + 1 < queue.count else {
            PXHUDCenter.shared.show(.info, "已经是最后一个")
            return
        }
        queueIndex += 1
        if let item = queue[safe: queueIndex] {
            open(url: item.url, title: item.title, headers: item.headers)
        }
    }

    func playPrevious() {
        guard queueIndex - 1 >= 0 else { return }
        queueIndex -= 1
        if let item = queue[safe: queueIndex] {
            open(url: item.url, title: item.title, headers: item.headers)
        }
    }

    // MARK: - 画中画

    func setupPiPIfNeeded() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        if pipController == nil {
            pipController = AVPictureInPictureController(playerLayer: layerHost.playerLayer)
            pipController?.delegate = self
            if #available(iOS 14.2, *) {
                pipController?.canStartPictureInPictureAutomaticallyFromInline = true
            }
        }
    }

    func togglePiP() {
        setupPiPIfNeeded()
        guard let pip = pipController else {
            PXHUDCenter.shared.show(.error, "当前设备不支持画中画")
            return
        }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            pip.startPictureInPicture()
        }
    }

    // MARK: - 截图 / 录像

    func captureScreenshot() {
        guard let item = player.currentItem, let output = videoOutput else {
            PXHUDCenter.shared.show(.error, "当前画面不可截取")
            return
        }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        if output.hasNewPixelBuffer(forItemTime: time), let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            if let image = PXCapture.image(from: buffer, orientation: .right) {
                PXCapture.save(image: image, to: PXConfig.Directory.captures)
                return
            }
        }
        // 回退：用 AssetImageGenerator 抓当前时间帧
        let generator = AVAssetImageGenerator(asset: item.asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter: .zero
        let target = CMTime(seconds: max(0, position), preferredTimescale: 600)
        if let cg = try? generator.copyCGImage(at: target, actualTime: nil) {
            PXCapture.save(image: UIImage(cgImage: cg), to: PXConfig.Directory.captures)
        } else {
            PXHUDCenter.shared.show(.error, "截图失败")
        }
    }

    func toggleRecording() {
        if isRecording {
            stopRecordingIfNeeded()
            return
        }
        guard let output = videoOutput else {
            PXHUDCenter.shared.show(.error, "当前无法录像")
            return
        }
        if recorder.start(output: output) {
            isRecording = true
            recordedSeconds = 0
            PXHUDCenter.shared.show(.info, "开始录像")
            startRecordTicker()
        } else {
            PXHUDCenter.shared.show(.error, "录像启动失败")
        }
    }

    private func stopRecordingIfNeeded() {
        guard isRecording else { return }
        isRecording = false
        recordTicker?.invalidate()
        recordTicker = nil
        if let url = recorder.stop() {
            PXHUDCenter.shared.show(.success, "已保存录像")
            PXLog.shared.append("录像保存：\(url.lastPathComponent)")
            PXLibraryStore.shared.reload()
        }
    }

    private var recordTicker: Timer?

    private func startRecordTicker() {
        recordTicker?.invalidate()
        recordTicker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.recordedSeconds += 1
            if self.recordedSeconds >= PXSettings.shared.maxRecordSeconds {
                self.stopRecordingIfNeeded()
            }
        }
    }

    // MARK: - 内部

    private func applyRate() {
        guard player.timeControlStatus != .paused else { return }
        player.rate = rate
    }

    private func configureOutput(for item: AVPlayerItem) {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attributes)
        if item.outputs.contains(where: { $0 is AVPlayerItemVideoOutput }) {
            return
        }
        item.add(output)
        videoOutput = output
    }

    private func observePlayer() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                      queue: .main) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds
            if seconds.isFinite { self.position = seconds }
            if let item = self.player.currentItem {
                let total = item.duration.seconds
                if total.isFinite, total > 0 { self.duration = total }
                if let range = item.loadedTimeRanges.first?.timeRangeValue {
                    let end = range.start.seconds + range.duration.seconds
                    if end.isFinite { self.buffered = max(self.buffered, end) }
                }
            }
            self.isPlaying = self.player.timeControlStatus == .playing
            self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            self.updateNowPlaying()

            if let url = self.currentURL, Date().timeIntervalSince(self.lastHistorySave) > 8, self.position > 1 {
                self.lastHistorySave = Date()
                PXHistoryStore.shared.updatePosition(address: url.absoluteString,
                                                    position: self.position,
                                                    duration: self.duration)
            }
        }

        rateObservation = player.observe(\.rate, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isPlaying = self.player.rate > 0
            }
        }

        controlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isPlaying = self.player.timeControlStatus == .playing
                self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            }
        }
    }

    private func observe(item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if item.status == .failed {
                    self.errorText = item.error?.localizedDescription ?? "播放失败"
                    self.isBuffering = false
                }
            }
        }

        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: item,
                                                             queue: .main) { [weak self] _ in
            guard let self else { return }
            if !self.queue.isEmpty, self.queueIndex + 1 < self.queue.count {
                self.playNext()
            } else {
                self.isPlaying = false
            }
        }
    }

    private func installObservers() {
        interruptObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                                   object: nil,
                                                                   queue: .main) { [weak self] note in
            guard let info = note.userInfo,
                  let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                self?.player.pause()
            } else if type == .ended {
                self?.resume()
            }
        }

        backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                                                    object: nil,
                                                                    queue: .main) { [weak self] _ in
            guard let self else { return }
            if !PXSettings.shared.backgroundAudio {
                self.player.pause()
            } else if PXSettings.shared.autoPiP, self.isPlaying {
                self.togglePiP()
            }
        }
    }

    private func updateNowPlaying() {
        guard isPresented else { return }
        PXNowPlaying.shared.update(title: title,
                                   duration: duration,
                                   position: position,
                                   rate: Double(rate),
                                   artwork: artwork)
    }
}

extension PXPlaybackManager: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        isPiPActive = true
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        isPiPActive = false
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        isPiPActive = false
        PXHUDCenter.shared.show(.error, "画中画失败：\(error.localizedDescription)")
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0, index < count else { return nil }
        return self[index]
    }
}
