import SwiftUI
import AVFoundation

final class PXMatrixSlot: ObservableObject, Identifiable {
    let id = UUID()
    let player = AVPlayer()
    let host = PXPlayerLayerHost()

    @Published var title: String = ""
    @Published var address: String = ""
    @Published var muted: Bool = true
    @Published var isPlaying: Bool = false
    @Published var aspect: PXAspectMode = .fit

    init() {
        host.playerLayer.player = player
        player.isMuted = true
        player.actionAtItemEnd = .pause
    }

    func load(url: URL, title: String) {
        self.title = title
        self.address = url.absoluteString
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        player.play()
        isPlaying = true
    }

    func setMuted(_ value: Bool) {
        muted = value
        player.isMuted = value
    }

    func setAspect(_ mode: PXAspectMode) {
        aspect = mode
        host.playerLayer.videoGravity = mode.gravity
    }

    func toggle() {
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
        isPlaying.toggle()
    }

    func clear() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        title = ""
        address = ""
        isPlaying = false
    }
}

/// 多屏矩阵：最多 4 路并发，音频只保留当前聚焦的一路。
final class PXMatrixEngine: ObservableObject {
    static let shared = PXMatrixEngine()

    @Published private(set) var slots: [PXMatrixSlot] = (0..<4).map { _ in PXMatrixSlot() }
    @Published var layout: Int = 4
    @Published var focused: Int = 0
    @Published var keepBackgroundAudio = false

    private var memoryObserver: NSObjectProtocol?

    private init() {
        slots[0].setMuted(false)
        memoryObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                                               object: nil,
                                                               queue: .main) { [weak self] _ in
            self?.handleMemoryWarning()
        }
    }

    deinit {
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
    }

    func load(urlString: String, title: String, index: Int) {
        guard index >= 0, index < slots.count, let url = URL(string: urlString) else { return }
        slots[index].load(url: url, title: title.isEmpty ? urlString : title)
        focus(index)
    }

    func loadFromHome(title: String, address: String) {
        guard let index = slots.firstIndex(where: { $0.address.isEmpty }) else {
            PXHUDCenter.shared.show(.error, "矩阵已满，先清空一个格子")
            return
        }
        load(urlString: address, title: title, index: index)
        PXHUDCenter.shared.show(.success, "已加入矩阵第 \(index + 1) 格")
    }

    func focus(_ index: Int) {
        guard index >= 0, index < slots.count else { return }
        focused = index
        for (offset, slot) in slots.enumerated() {
            slot.setMuted(offset != index)
        }
    }

    func toggleMute(_ index: Int) {
        guard index >= 0, index < slots.count else { return }
        if index == focused {
            slots[index].setMuted(!slots[index].muted)
        } else {
            focus(index)
        }
    }

    func clear(_ index: Int) {
        guard index >= 0, index < slots.count else { return }
        slots[index].clear()
    }

    func destroyAll() {
        for slot in slots { slot.clear() }
        layout = 4
        focused = 0
        slots[0].setMuted(false)
        PXHUDCenter.shared.show(.info, "矩阵已销毁")
    }

    func setLayout(_ value: Int) {
        layout = max(1, min(value, 4))
        if layout < 4 {
            for index in layout..<4 where !slots[index].address.isEmpty {
                slots[index].clear()
            }
        }
    }

    func handleMemoryWarning() {
        PXLog.shared.append("收到内存警告，矩阵降级为单屏")
        if layout > 1 {
            setLayout(1)
        }
        PXHUDCenter.shared.show(.error, "内存警告：已回收多余画面")
    }

    var activeCount: Int {
        slots.filter { !$0.address.isEmpty }.count
    }
}

struct PXMatrixView: View {
    @ObservedObject private var engine = PXMatrixEngine.shared
    @ObservedObject private var settings = PXSettings.shared
    @State private var editingIndex: Int?
    @State private var inputAddress = ""

    private var columns: [GridItem] {
        let count = engine.layout == 1 ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 6), count: count)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(0..<min(engine.layout, 4), id: \.self) { index in
                        slotView(index: index)
                    }
                }
                .padding(6)

                VStack(spacing: 10) {
                    Text("同一时间只有聚焦的画面出声，点击画面即可切换。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        Button {
                            engine.setLayout(engine.layout == 1 ? 4 : 1)
                        } label: {
                            Label(engine.layout == 1 ? "分屏" : "单屏", systemImage: engine.layout == 1 ? "square.grid.2x2" : "rectangle")
                        }
                        .buttonStyle(.bordered)

                        Button(role: .destructive) {
                            engine.destroyAll()
                        } label: {
                            Label("销毁矩阵", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.footnote)
                }
                .padding(.bottom, 20)
            }
            .navigationTitle("矩阵 · \(engine.activeCount)/4")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach([1, 2, 4], id: \.self) { value in
                            Button {
                                engine.setLayout(value)
                            } label: {
                                if engine.layout == value {
                                    Label("\(value) 屏", systemImage: "checkmark")
                                } else {
                                    Text("\(value) 屏")
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "rectangle.split.2x2")
                    }
                }
            }
            .sheet(item: Binding(get: { editingIndex.map { MatrixEditTarget(index: $0) } },
                                 set: { editingIndex = $0?.index })) { target in
                editSheet(index: target.index)
            }
        }
    }

    private func slotView(index: Int) -> some View {
        let slot = engine.slots[index]
        return ZStack {
            PXMatrixSurface(host: slot.host)
            VStack {
                HStack {
                    Text(slot.title.isEmpty ? "第 \(index + 1) 屏" : slot.title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.45), in: Capsule())
                    Spacer()
                    Button {
                        engine.toggleMute(index)
                    } label: {
                        Image(systemName: slot.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                }
                Spacer()
                if slot.address.isEmpty {
                    Button {
                        inputAddress = ""
                        editingIndex = index
                    } label: {
                        Label("添加流", systemImage: "plus")
                            .font(.caption2)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.45), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(4)
            if index == engine.focused && !slot.address.isEmpty {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(settings.theme.color, lineWidth: 2)
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onTapGesture {
            if slot.address.isEmpty {
                inputAddress = ""
                editingIndex = index
            } else {
                engine.focus(index)
            }
        }
        .contextMenu {
            if !slot.address.isEmpty {
                Button {
                    PXPlaybackManager.shared.open(url: URL(string: slot.address) ?? URL(fileURLWithPath: "/"),
                                                  title: slot.title.isEmpty ? "矩阵画面" : slot.title)
                } label: { Label("用全屏播放器打开", systemImage: "arrow.up.left.and.arrow.down.right") }
                Button {
                    engine.clear(index)
                } label: { Label("清空该屏", systemImage: "xmark") }
            } else {
                Button {
                    inputAddress = ""
                    editingIndex = index
                } label: { Label("添加播放地址", systemImage: "plus") }
            }
        }
    }

    private func editSheet(index: Int) -> some View {
        NavigationStack {
            Form {
                Section("播放地址") {
                    TextField("https://example.com/live.m3u8", text: $inputAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }
                Section {
                    Button {
                        guard PXConfig.isPlayable(inputAddress.trimmed) else {
                            PXHUDCenter.shared.show(.error, "地址无效")
                            return
                        }
                        engine.load(urlString: inputAddress.trimmed, title: "第 \(index + 1) 屏", index: index)
                        editingIndex = nil
                    } label: {
                        Label("开始播放", systemImage: "play.fill")
                    }
                }
            }
            .navigationTitle("第 \(index + 1) 屏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { editingIndex = nil }
                }
            }
        }
        .presentationDetents([.height(240)])
    }
}

struct MatrixEditTarget: Identifiable {
    let index: Int
    var id: Int { index }
}

struct PXMatrixSurface: UIViewRepresentable {
    let host: PXPlayerLayerHost

    func makeUIView(context: Context) -> PXPlayerLayerHost {
        host.backgroundColor = .black
        return host
    }

    func updateUIView(_ uiView: PXPlayerLayerHost, context: Context) {}
}
