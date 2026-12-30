import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b, a: Double
        switch cleaned.count {
        case 3:
            r = Double((value >> 8) * 17) / 255
            g = Double((value >> 4 & 0xF) * 17) / 255
            b = Double((value & 0xF) * 17) / 255
            a = 1
        case 6:
            r = Double(value >> 16) / 255
            g = Double(value >> 8 & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        case 8:
            r = Double(value >> 24) / 255
            g = Double(value >> 16 & 0xFF) / 255
            b = Double(value >> 8 & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        default:
            r = 0.5; g = 0.5; b = 0.5; a = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var isWebLink: Bool {
        let lower = lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("rtmp://")
            || lower.hasPrefix("rtsp://") || lower.hasPrefix("file://")
    }

    func truncated(_ limit: Int) -> String {
        count > limit ? String(prefix(limit)) + "…" : self
    }
}

extension Double {
    var pxTimeText: String {
        guard isFinite, self >= 0 else { return "00:00" }
        let total = Int(self.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

extension Data {
    var pxHex: String { map { String(format: "%02x", $0) }.joined() }

    init?(pxHex: String) {
        var data = Data()
        var index = pxHex.startIndex
        while index < pxHex.endIndex {
            let next = pxHex.index(index, offsetBy: 2, limitedBy: pxHex.endIndex) ?? pxHex.endIndex
            guard let byte = UInt8(pxHex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        self = data
    }
}

extension URL {
    var isLocalFile: Bool { isFileURL }
}

extension View {
    func pxCard(corner: CGFloat = 14, padding: CGFloat = 12) -> some View {
        self.padding(padding)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    func pxHidden(_ hidden: Bool) -> some View {
        opacity(hidden ? 0 : 1)
    }
}

enum PXFormatter {
    static let bytes: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f
    }()

    static let date: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
}

enum PXHaptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

enum PXOrientation {
    static func lockPortrait() {
        apply(.portrait)
    }

    static func lockLandscape() {
        apply(.landscape)
    }

    static func apply(_ mask: UIInterfaceOrientationMask) {
        PXAppDelegate.orientationLock = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        UIViewController.attemptRotationToDeviceOrientation()
    }
}
