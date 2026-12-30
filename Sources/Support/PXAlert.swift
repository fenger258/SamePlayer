import UIKit

/// 统一的弹窗入口：脚本、设置、播放器都走这里，避免 UIKit 层级混乱。
enum PXAlert {
    static func topViewController(_ base: UIViewController? = nil) -> UIViewController? {
        let root = base ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })?
            .rootViewController

        if let nav = root as? UINavigationController {
            return topViewController(nav.visibleViewController)
        }
        if let tab = root as? UITabBarController, let selected = tab.selectedViewController {
            return topViewController(selected)
        }
        if let presented = root?.presentedViewController {
            return topViewController(presented)
        }
        return root
    }

    static func message(title: String, message: String, on: UIViewController? = nil) {
        DispatchQueue.main.async {
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            topViewController(on)?.present(alert, animated: true)
        }
    }

    static func confirm(title: String,
                        message: String,
                        confirmTitle: String = "确定",
                        destructive: Bool = true,
                        completion: @escaping (Bool) -> Void) {
        DispatchQueue.main.async {
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completion(false) })
            alert.addAction(UIAlertAction(title: confirmTitle, style: destructive ? .destructive : .default) { _ in
                completion(true)
            })
            topViewController()?.present(alert, animated: true)
        }
    }

    static func prompt(title: String,
                       message: String? = nil,
                       placeholder: String,
                       initial: String = "",
                       keyboard: UIKeyboardType = .URL,
                       confirmTitle: String = "确定",
                       completion: @escaping (String) -> Void) {
        DispatchQueue.main.async {
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addTextField { field in
                field.placeholder = placeholder
                field.text = initial
                field.keyboardType = keyboard
                field.autocapitalizationType = .none
                field.autocorrectionType = .no
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: confirmTitle, style: .default) { _ in
                completion(alert.textFields?.first?.text ?? "")
            })
            topViewController()?.present(alert, animated: true)
        }
    }

    /// 兼容 iUI.alert 的 iOS 风格描述：'标题', '取消:cancel', '删除:destructive', '输入框:textField'
    struct Item {
        var title: String
        var style: UIAlertAction.Style
        var isTextField: Bool
    }

    static func parse(_ actions: [String]) -> [Item] {
        actions.map { raw in
            let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
            let title = parts.first ?? raw
            let flag = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces).lowercased() : ""
            if flag == "textfield" {
                return Item(title: title, style: .default, isTextField: true)
            }
            if flag == "destructive" {
                return Item(title: title, style: .destructive, isTextField: false)
            }
            if flag == "cancel" {
                return Item(title: title, style: .cancel, isTextField: false)
            }
            return Item(title: title, style: .default, isTextField: false)
        }
    }

    static func sheet(title: String,
                      message: String,
                      actions: [String],
                      callback: @escaping (Int, String, [String]) -> Void) {
        let items = parse(actions)
        DispatchQueue.main.async {
            let alert = UIAlertController(title: title, message: message.isEmpty ? nil : message, preferredStyle: .alert)
            for item in items where item.isTextField {
                alert.addTextField { field in
                    field.placeholder = item.title
                    field.autocapitalizationType = .none
                    field.autocorrectionType = .no
                }
            }

            let textFieldCount = items.filter { $0.isTextField }.count
            for (index, item) in items.enumerated() {
                alert.addAction(UIAlertAction(title: item.title, style: item.style) { _ in
                    let texts = (alert.textFields ?? []).map { $0.text ?? "" }
                    callback(index, item.title, texts)
                })
            }
            if textFieldCount == 0 && items.isEmpty {
                alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
            }
            topViewController()?.present(alert, animated: true)
        }
    }
}
