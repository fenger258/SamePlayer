import SwiftUI

enum PXHUDStyle: String {
    case wait, success, error, info

    var icon: String {
        switch self {
        case .wait: return "hourglass"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .wait: return .white
        case .success: return Color(hex: "#33C759")
        case .error: return Color(hex: "#FF5A5F")
        case .info: return Color(hex: "#4A9BFF")
        }
    }
}

final class PXHUDCenter: ObservableObject {
    static let shared = PXHUDCenter()

    @Published var style: PXHUDStyle?
    @Published var message: String = ""
    @Published var isVisible = false

    private var hideWorkItem: DispatchWorkItem?
    private var token = 0

    private init() {}

    func show(_ style: PXHUDStyle, _ message: String, autoHide: Double = 2.2) {
        token += 1
        let current = token
        self.style = style
        self.message = message
        withAnimation(.easeOut(duration: 0.18)) { isVisible = true }

        hideWorkItem?.cancel()
        guard autoHide > 0 else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.token == current else { return }
            self.clear()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + autoHide, execute: item)
    }

    func clear() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        withAnimation(.easeIn(duration: 0.18)) { isVisible = false }
    }
}

struct PXHUDView: View {
    @ObservedObject private var hud = PXHUDCenter.shared

    var body: some View {
        VStack {
            if hud.isVisible, let style = hud.style {
                HStack(spacing: 10) {
                    if style == .wait {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: style.icon).foregroundStyle(style.tint)
                    }
                    Text(hud.message)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer()
        }
        .animation(.easeOut(duration: 0.18), value: hud.isVisible)
        .allowsHitTesting(false)
    }
}

final class PXLog: ObservableObject {
    static let shared = PXLog()

    @Published private(set) var lines: [String] = []

    private let limit = 600
    private let queue = DispatchQueue(label: "com.sameplayer.log")

    private init() {}

    func append(_ text: String) {
        let stamp = PXFormatter.date.string(from: Date())
        let line = "[\(stamp)] \(text)"
        DispatchQueue.main.async {
            self.lines.append(line)
            if self.lines.count > self.limit {
                self.lines.removeFirst(self.lines.count - self.limit)
            }
        }
        NSLog("[SamePlayer] \(text)")
        queue.async { Self.persist(line) }
    }

    /// 追加写入 Documents/pxlog.txt，便于真机/CI 排障
    private static func persist(_ line: String) {
        let url = PXConfig.Directory.documents.appendingPathComponent("pxlog.txt")
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            handle.seekToEndOfFile()
            handle.write(data)
            if handle.offsetInFile > 2_000_000 {
                // 简单截断，避免无限增长
                try? handle.truncate(atOffset: 0)
            }
        } else {
            try? data.write(to: url)
        }
    }

    func clear() {
        DispatchQueue.main.async { self.lines.removeAll() }
    }

    var joined: String { lines.joined(separator: "\n") }
}
