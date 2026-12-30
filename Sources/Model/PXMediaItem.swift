import Foundation

struct PXMediaItem: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String = ""
    var plat: String = ""
    var image: String = ""
    var address: String = ""
    var time: String = ""
    var hot: String = ""
    var type: String = ""
    var typeInfo: String = ""
    var typeImage: String = ""
    var typeColor: String = ""
    var pushNext: Bool = false
    var note: String = ""
    var index: Int = 0

    var hasAddress: Bool { !address.trimmed.isEmpty }

    var playURL: URL? {
        let value = address.trimmed
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("/") {
            return URL(fileURLWithPath: value)
        }
        return URL(string: value)
    }

    static func parse(_ raw: [String: Any], index: Int) -> PXMediaItem {
        var item = PXMediaItem()
        item.index = index
        item.name = str(raw["name"])
        item.plat = str(raw["plat"])
        item.image = str(raw["image"])
        item.address = str(raw["address"])
        item.time = str(raw["time"])
        item.hot = str(raw["hot"])
        item.type = str(raw["type"])
        item.typeInfo = str(raw["typeInfo"])
        item.typeImage = str(raw["typeImage"])
        item.typeColor = str(raw["typeColor"])
        item.note = str(raw["note"])
        item.pushNext = bool(raw["pushNext"])
        return item
    }

    private static func str(_ value: Any?) -> String {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        case let d as Double: return String(d)
        case let i as Int: return String(i)
        case .none: return ""
        case .some(let other): return String(describing: other)
        }
    }

    private static func bool(_ value: Any?) -> Bool {
        switch value {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String: return s == "1" || s.lowercased() == "true"
        default: return false
        }
    }
}

struct PXPagePayload: Equatable {
    var title: String = ""
    var canPlay: Bool = true
    var mutableDuty: Bool = false
    var items: [PXMediaItem] = []

    static let empty = PXPagePayload()
}

struct PXPage: Identifiable {
    let id = UUID()
    var scriptID: String = ""
    var scriptName: String = ""
    var number: Int = 1
    var index: Int = 0
    var pageIndex: Int = 0
    var payload: PXPagePayload = .empty
    var isLoading: Bool = false
    var didLoad: Bool = false
    var errorText: String?
    var hasMore: Bool = false
}

struct PXScript: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String = "未命名脚本"
    var url: String = ""
    var code: String = ""
    var enabled: Bool = true
    var updatedAt: Date = Date()
    var note: String = ""

    var isRemote: Bool { url.trimmed.isWebLink }
}

struct PXDownloadRecord: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var title: String = ""
    var remoteURL: String = ""
    var localPath: String = ""
    var totalBytes: Int64 = 0
    var receivedBytes: Int64 = 0
    var state: String = "waiting"   // waiting / running / paused / finished / failed
    var isHLS: Bool = false
    var createdAt: Date = Date()
    var errorText: String = ""

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, Double(receivedBytes) / Double(totalBytes))
    }

    var localURL: URL? {
        localPath.isEmpty ? nil : URL(fileURLWithPath: localPath)
    }
}

struct PXHistoryRecord: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var title: String = ""
    var address: String = ""
    var image: String = ""
    var position: Double = 0
    var duration: Double = 0
    var updatedAt: Date = Date()
    var scriptID: String = ""
}

struct PXQueueItem: Identifiable, Hashable {
    var id: String = UUID().uuidString
    var title: String
    var url: URL
    var headers: [String: String] = [:]
}
