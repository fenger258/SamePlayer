import Foundation
import UserNotifications
import UIKit

/// 本地通知（对应脚本里的 iNotify.notify）。不做远程推送，全部在设备本地生成。
final class PXNotificationCenter: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = PXNotificationCenter()

    @Published private(set) var authorized = false

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async { self.authorized = granted }
        }
    }

    static func post(title: String, subtitle: String, detail: String, metaJSON: String, scriptID: String) {
        var meta: [String: Any] = [:]
        if let data = metaJSON.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            meta = object
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = detail
        content.sound = .default
        content.userInfo = meta.merging(["scriptID": scriptID]) { first, _ in first }

        let identifier = UUID().uuidString
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                PXLog.shared.append("通知发送失败: \(error.localizedDescription)")
            }
        }

        DispatchQueue.main.async {
            PXHUDCenter.shared.show(.info, detail.isEmpty ? title : "\(title)：\(detail)")
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let address = info["open-url"] as? String, let url = URL(string: address) {
            DispatchQueue.main.async {
                PXPlaybackManager.shared.open(url: url, title: "来自通知", headers: [:], artwork: info["media-url"] as? String ?? "", scriptID: nil)
            }
        }
        completionHandler()
    }
}
