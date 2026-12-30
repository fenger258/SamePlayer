import Foundation
import UIKit

/// 剪贴板守护：回到前台时若复制了可播放链接，提示一键入库。
final class PXClipboardDaemon: ObservableObject {
    static let shared = PXClipboardDaemon()

    private let key = "px_pasteboard_change_count"
    private var started = false
    private var observer: NSObjectProtocol?

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                         object: nil,
                                                         queue: .main) { [weak self] _ in
            self?.check()
        }
    }

    private func check() {
        guard PXSettings.shared.clipboardDetect else { return }
        let pasteboard = UIPasteboard.general
        guard pasteboard.hasStrings else { return }
        let count = pasteboard.changeCount
        let stored = UserDefaults.standard.integer(forKey: key)
        guard count != stored else { return }
        UserDefaults.standard.set(count, forKey: key)

        guard let text = pasteboard.string?.trimmed, text.count < 2048, PXConfig.isPlayable(text) else { return }
        PXAlert.confirm(title: "发现可播放链接",
                        message: text.truncated(80),
                        confirmTitle: "加入媒体库",
                        destructive: false) { confirmed in
            guard confirmed else { return }
            PXLibraryStore.shared.addRemoteLink(name: "剪贴板链接", address: text)
        }
    }
}
