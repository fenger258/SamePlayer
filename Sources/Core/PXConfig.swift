import Foundation

enum PXConfig {
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.0.0"
    }

    static var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "20"
    }

    static var bundleID: String {
        Bundle.main.bundleIdentifier ?? "com.sameplayer.app"
    }

    static let displayName = "同播"
    static let scheme = "iplayer2"
    static let supportEmail = "support@sameplayer.local"

    /// 首页默认演示源，方便首次启动就能看到效果。
    static let demoScriptURL = "https://raw.githubusercontent.com/iiplayer/Example/refs/heads/main/example.js"

    enum Directory {
        static var documents: URL {
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        }

        static func make(_ name: String) -> URL {
            let url = documents.appendingPathComponent(name, isDirectory: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            }
            return url
        }

        static var media: URL { make("Media") }
        static var downloads: URL { make("Downloads") }
        static var captures: URL { make("Captures") }
        static var recordings: URL { make("Recordings") }
        static var scripts: URL { make("Scripts") }
        static var support: URL { make("Support") }

        static var scriptIndexFile: URL { support.appendingPathComponent("scripts.json") }
        static var historyFile: URL { support.appendingPathComponent("history.json") }
        static var downloadsFile: URL { support.appendingPathComponent("downloads.json") }
    }

    /// 支持的播放地址协议
    static let supportedSchemes: Set<String> = [
        "http", "https", "file", "rtmp", "rtsp", "rtmps", "mms", "ftp", "artc"
    ]

    static func isPlayable(_ address: String) -> Bool {
        guard let scheme = URL(string: address)?.scheme?.lowercased() else { return false }
        return supportedSchemes.contains(scheme)
    }
}

enum PXURLOpen {
    @discardableResult
    static func handle(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        guard ["iplayer2", "sameplayer"].contains(scheme) else { return false }
        let host = url.host?.lowercased() ?? ""
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = comps?.queryItems ?? []

        if host == "import" {
            if let payload = query.first(where: { $0.name == "payload" })?.value {
                PXSharePayload.importPayload(payload)
            }
            return true
        }
        if host == "play" {
            if let target = query.first(where: { $0.name == "url" })?.value,
               let u = URL(string: target) {
                PXPlaybackManager.shared.open(url: u, title: query.first(where: { $0.name == "title" })?.value ?? "")
            }
            return true
        }
        if host == "script" {
            if let target = query.first(where: { $0.name == "url" })?.value {
                PXScriptStore.shared.addFromRemote(target)
            }
            return true
        }
        return false
    }
}
