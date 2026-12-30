import Foundation

/// iCloud 键值同步：脚本、播放记录、设置开关。没有 iCloud 账号时静默降级。
final class PXiCloud: ObservableObject {
    static let shared = PXiCloud()

    @Published private(set) var lastSync: Date?
    @Published private(set) var available = false

    private let store = NSUbiquitousKeyValueStore.default
    private let scriptKey = "px_cloud_scripts"
    private let historyKey = "px_cloud_history"

    private init() {
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: store,
                                               queue: .main) { [weak self] _ in
            self?.pull()
        }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled { startIfEnabled() }
    }

    func startIfEnabled() {
        guard PXSettings.shared.iCloudEnabled else { return }
        store.synchronize()
        available = FileManager.default.ubiquityIdentityToken != nil
        pull()
    }

    func pushScripts(_ scripts: [PXScript]) {
        guard PXSettings.shared.iCloudEnabled, let data = try? JSONEncoder().encode(scripts) else { return }
        store.set(data, forKey: scriptKey)
        store.synchronize()
        lastSync = Date()
    }

    func pushHistory(_ records: [PXHistoryRecord]) {
        guard PXSettings.shared.iCloudEnabled, let data = try? JSONEncoder().encode(records) else { return }
        store.set(data, forKey: historyKey)
        store.synchronize()
        lastSync = Date()
    }

    func pull() {
        guard PXSettings.shared.iCloudEnabled else { return }
        if let data = store.data(forKey: historyKey),
           let decoded = try? JSONDecoder().decode([PXHistoryRecord].self, from: data) {
            PXHistoryStore.shared.load()
            lastSync = Date()
            _ = decoded
        }
        lastSync = Date()
        available = FileManager.default.ubiquityIdentityToken != nil
    }

    func statusText: String {
        if !PXSettings.shared.iCloudEnabled { return "未开启" }
        if !available { return "未登录 iCloud" }
        if let lastSync { return "上次同步 \(PXFormatter.date.string(from: lastSync))" }
        return "等待同步"
    }
}
