import SwiftUI
import AVKit
import MediaPlayer

struct PXVideoSurface: UIViewRepresentable {
    let host: PXPlayerLayerHost

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        host.frame = container.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(host)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct PXAirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .systemBlue
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct PXPlayerScreen: View {
    @EnvironmentObject private var playback: PXPlaybackManager
    @EnvironmentObject private var settings: PXSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showControls = true
    @State private var hideWorkItem: DispatchWorkItem?
    @State private var dragState: DragState = .none
    @State private var dragValue: Double = 0
    @State private var isLandscape = true
    @State private var sliderEditing = false
    @State private var sliderValue: Double = 0
    @State private var showPlaylist = false
    @State private var boostSpeed = false

    private enum DragState {
        case none, seeking, brightness, volume
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if playback.isStreamMode, let pipeline = playback.stream {
                PXFMVideoView(pipeline: pipeline)
                    .ignoresSafeArea()
            } else {
                PXVideoSurface(host: playback.layerHost)
                    .ignoresSafeArea()
            }

            gestureLayer

            if playback.isBuffering && playback.errorText == nil {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.4)
            }

            if playback.errorText != nil {
                errorOverlay
            }

            if showControls {
                controls
                    .transition(.opacity)
            }

            if dragState != .none {
                dragIndicator
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showControls)
        .onAppear {
            if PXDebug.stayPortrait {
                isLandscape = false
            } else {
                PXOrientation.lockLandscape()
                isLandscape = true
            }
            scheduleHide()
        }
        .onDisappear {
            PXOrientation.lockPortrait()
        }
        .onChange(of: playback.isPlaying) { _ in
            scheduleHide()
        }
        .sheet(isPresented: $showPlaylist) {
            playlistSheet
        }
    }

    // MARK: - 手势层

    private var gestureLayer: some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2)
                        .onEnded { value in
                            guard settings.gesturesEnabled, !playback.isLocked else { return }
                            let isLeft = value.location.x < proxy.size.width / 2
                            playback.skip(isLeft ? -10 : 10)
                            PXHUDCenter.shared.show(.info, isLeft ? "◀︎ 10 秒" : "10 秒 ▶︎")
                            showControls = true
                            scheduleHide()
                        }
                )
                .simultaneousGesture(
                    TapGesture(count: 1)
                        .onEnded {
                            showControls.toggle()
                            if showControls { scheduleHide() } else { hideWorkItem?.cancel() }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24)
                        .onChanged { value in
                            guard settings.gesturesEnabled, !playback.isLocked else { return }
                            if dragState == .none {
                                if abs(value.translation.width) > abs(value.translation.height) {
                                    dragState = .seeking
                                    dragValue = playback.position
                                } else if value.startLocation.x < proxy.size.width / 2 {
                                    dragState = .brightness
                                    dragValue = Double(UIScreen.main.brightness)
                                } else {
                                    dragState = .volume
                                    dragValue = Double(playback.player.volume)
                                }
                            }
                            switch dragState {
                            case .seeking:
                                let delta = Double(value.translation.width) / 3.0
                                let target = max(0, min(playback.position + delta, max(playback.duration, 0)))
                                dragValue = target
                            case .brightness:
                                let delta = Double(-value.translation.height) / Double(proxy.size.height)
                                let target = max(0.02, min(1, dragValue + delta))
                                UIScreen.main.brightness = CGFloat(target)
                            case .volume:
                                let delta = Double(-value.translation.height) / Double(proxy.size.height)
                                let target = max(0, min(1, dragValue + delta))
                                playback.player.volume = Float(target)
                                dragValue = target
                            case .none:
                                break
                            }
                        }
                        .onEnded { _ in
                            if dragState == .seeking {
                                playback.seek(to: dragValue)
                            }
                            dragState = .none
                            scheduleHide()
                        }
                )
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.6)
                        .onEnded { _ in
                            guard settings.gesturesEnabled, !playback.isLocked else { return }
                            boostSpeed = true
                            playback.setRate(2)
                            PXHUDCenter.shared.show(.info, "2× 快进中")
                        }
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .onEnded { _ in
                            if boostSpeed {
                                boostSpeed = false
                                playback.setRate(1)
                            }
                        }
                )
        }
    }

    private var dragIndicator: some View {
        VStack(spacing: 8) {
            switch dragState {
            case .seeking:
                Text(dragValue.pxTimeText).font(.title3.weight(.semibold))
                Text("松手跳转").font(.caption).foregroundStyle(.secondary)
            case .brightness:
                Image(systemName: "sun.max.fill")
                ProgressView(value: UIScreen.main.brightness).frame(width: 120)
            case .volume:
                Image(systemName: "speaker.wave.2.fill")
                ProgressView(value: Double(playback.player.volume)).frame(width: 120)
            case .none:
                EmptyView()
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 控件

    private var controls: some View {
        VStack {
            topBar
            Spacer()
            if !playback.isLocked {
                centerControls
            }
            Spacer()
            bottomBar
        }
        .background(
            LinearGradient(colors: [.black.opacity(0.6), .clear, .clear, .black.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {
                playback.close()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(playback.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if playback.isRecording {
                    Label("录像中 \(Int(playback.recordedSeconds))s", systemImage: "record.circle")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }

            Spacer()

            Button {
                playback.isLocked.toggle()
                PXHUDCenter.shared.show(.info, playback.isLocked ? "手势已锁定" : "手势已解锁")
                scheduleHide()
            } label: {
                Image(systemName: playback.isLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
            }

            Menu {
                Button {
                    playback.captureScreenshot()
                } label: { Label("截图", systemImage: "camera") }

                Button {
                    playback.toggleRecording()
                } label: {
                    Label(playback.isRecording ? "停止录像" : "开始录像", systemImage: "record.circle")
                }

                Button {
                    playback.togglePiP()
                } label: { Label("画中画", systemImage: "pip") }

                Button {
                    if let url = playback.currentURL {
                        PXDownloadManager.shared.start(title: playback.title, urlString: url.absoluteString)
                    }
                } label: { Label("下载到本地", systemImage: "arrow.down.circle") }

                Button {
                    if let url = playback.currentURL {
                        PXShare.present(text: url.absoluteString)
                    }
                } label: { Label("分享地址", systemImage: "square.and.arrow.up") }

                Button {
                    isLandscape.toggle()
                    if isLandscape { PXOrientation.lockLandscape() } else { PXOrientation.lockPortrait() }
                } label: {
                    Label(isLandscape ? "竖屏查看" : "横屏查看", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private var centerControls: some View {
        HStack(spacing: 44) {
            Button {
                playback.playPrevious()
            } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 22))
            }
            .opacity(playback.queue.isEmpty ? 0 : 1)

            Button {
                playback.toggle()
                scheduleHide()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30))
                    .frame(width: 62, height: 62)
                    .background(.black.opacity(0.35), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
            }

            Button {
                playback.playNext()
            } label: {
                Image(systemName: "forward.end.fill").font(.system(size: 22))
            }
            .opacity(playback.queue.isEmpty ? 0 : 1)
        }
        .foregroundStyle(.white)
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text((sliderEditing ? sliderValue : playback.position).pxTimeText)
                    .font(.caption.monospacedDigit())
                    .frame(width: 52, alignment: .leading)

                Slider(value: Binding(get: {
                    sliderEditing ? sliderValue : playback.position
                }, set: { value in
                    sliderValue = value
                }), in: 0...max(playback.duration, 1), onEditingChanged: { editing in
                    sliderEditing = editing
                    if editing {
                        sliderValue = playback.position
                    } else {
                        playback.seek(to: sliderValue)
                        scheduleHide()
                    }
                })
                .tint(.white)
                .disabled(playback.isStreamMode && playback.duration <= 0)

                Text(playback.duration.pxTimeText)
                    .font(.caption.monospacedDigit())
                    .frame(width: 52, alignment: .trailing)
            }
            .foregroundStyle(.white)

            HStack(spacing: 18) {
                Menu {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0], id: \.self) { value in
                        Button {
                            playback.setRate(Float(value))
                        } label: {
                            if abs(playback.rate - Float(value)) < 0.01 {
                                Label("\(value, specifier: "%.2f")×", systemImage: "checkmark")
                            } else {
                                Text("\(value, specifier: "%.2f")×")
                            }
                        }
                    }
                } label: {
                    Text(String(format: "%.2f×", playback.rate))
                        .font(.caption.weight(.semibold))
                }

                Button {
                    playback.cycleAspect()
                } label: {
                    Image(systemName: playback.aspect == .fill ? "rectangle.fill" : "rectangle")
                }

                AirPlayWrapper()

                Spacer()

                Button {
                    showPlaylist = true
                } label: {
                    Image(systemName: "list.bullet")
                }

                Button {
                    playback.togglePiP()
                } label: {
                    Image(systemName: playback.isPiPActive ? "pip.fill" : "pip")
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
    }

    private var errorOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30))
                .foregroundStyle(.yellow)
            Text("播放失败").font(.headline)
            Text(playback.errorText ?? "")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("返回") {
                playback.close()
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var playlistSheet: some View {
        NavigationStack {
            List {
                if playback.queue.isEmpty {
                    Text("当前是单条播放，没有播放列表。").foregroundStyle(.secondary)
                }
                ForEach(Array(playback.queue.enumerated()), id: \.offset) { index, item in
                    Button {
                        playback.queueIndex = index
                        playback.open(url: item.url, title: item.title)
                        showPlaylist = false
                    } label: {
                        HStack {
                            Text("\(index + 1). \(item.title)").lineLimit(1)
                            Spacer()
                            if index == playback.queueIndex {
                                Image(systemName: "speaker.wave.2.fill")
                            }
                        }
                    }
                }
            }
            .navigationTitle("播放列表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showPlaylist = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func scheduleHide() {
        hideWorkItem?.cancel()
        guard !playback.isLocked else { return }
        let item = DispatchWorkItem {
            withAnimation { showControls = false }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: item)
    }
}

struct AirPlayWrapper: View {
    var body: some View {
        PXAirPlayButton()
            .frame(width: 26, height: 26)
    }
}
