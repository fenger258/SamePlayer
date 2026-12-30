import Foundation
import AVFoundation
import UIKit

struct PXLocalFile: Identifiable, Hashable {
    enum Kind: String {
        case video, image, other
    }

    var url: URL
    var name: String
    var size: Int64
    var modified: Date
    var kind: Kind

    var id: String { url.absoluteString }

    var sizeText: String { PXFormatter.bytes.string(fromByteCount: size) }

    init(url: URL) {
        self.url = url
        self.name = url.deletingPathExtension().lastPathComponent
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        self.size = Int64(values?.fileSize ?? 0)
        self.modified = values?.contentModificationDate ?? Date()
        switch url.pathExtension.lowercased() {
        case "mp4", "mov", "m4v", "mkv", "avi", "ts", "flv", "m3u8", "mpg", "wmv", "webm":
            self.kind = .video
        case "png", "jpg", "jpeg", "heic", "gif", "webp":
            self.kind = .image
        default:
            self.kind = .other
        }
    }
}

struct PXLinkItem: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var name: String = ""
    var address: String = ""
    var image: String = ""
    var createdAt: Date = Date()
}

final class PXLibraryStore: ObservableObject {
    static let shared = PXLibraryStore()

    @Published private(set) var media: [PXLocalFile] = []
    @Published private(set) var captures: [PXLocalFile] = []
    @Published private(set) var recordings: [PXLocalFile] = []
    @Published private(set) var links: [PXLinkItem] = []

    private let linkFile: URL = PXConfig.Directory.support.appendingPathComponent("links.json")

    private init() {
        loadLinks()
    }

    func reload() {
        media = scan(PXConfig.Directory.media) + scan(PXConfig.Directory.downloads)
        captures = scan(PXConfig.Directory.captures).filter { $0.kind == .image }
        recordings = scan(PXConfig.Directory.recordings).filter { $0.kind == .video }
        media.sort { $0.modified > $1.modified }
        captures.sort { $0.modified > $1.modified }
        recordings.sort { $0.modified > $1.modified }
    }

    private func scan(_ directory: URL) -> [PXLocalFile] {
        guard let contents = try? FileManager.default.contentsOfDirectory(at: directory,
                                                                        includingPropertiesForKeys: nil,
                                                                        options: [.skipsHiddenFiles]) else { return [] }
        return contents
            .filter { !$0.hasDirectoryPath }
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .map { PXLocalFile(url: $0) }
    }

    func importFile(from url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let destination = uniqueDestination(in: PXConfig.Directory.media, name: url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: destination)
        reload()
        PXHUDCenter.shared.show(.success, "已导入 \(destination.lastPathComponent)")
    }

    func importData(_ data: Data, name: String, to directory: URL) throws {
        let destination = uniqueDestination(in: directory, name: name)
        try data.write(to: destination, options: .atomic)
        reload()
    }

    private func uniqueDestination(in directory: URL, name: String) -> URL {
        var candidate = directory.appendingPathComponent(name)
        var counter = 1
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        while FileManager.default.fileExists(atPath: candidate.path) {
            let newName = ext.isEmpty ? "\(base)-\(counter)" : "\(base)-\(counter).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            counter += 1
        }
        return candidate
    }

    func delete(_ file: PXLocalFile) {
        try? FileManager.default.removeItem(at: file.url)
        PXLibraryStore.shared.reload()
    }

    func rename(_ file: PXLocalFile, to name: String) {
        let ext = file.url.pathExtension
        let clean = name.trimmed
        guard !clean.isEmpty else { return }
        let target = file.url.deletingLastPathComponent()
            .appendingPathComponent(ext.isEmpty ? clean : "\(clean).\(ext)")
        try? FileManager.default.moveItem(at: file.url, to: target)
        reload()
    }

    // MARK: - 手动链接

    private func loadLinks() {
        guard let data = try? Data(contentsOf: linkFile),
              let decoded = try? JSONDecoder().decode([PXLinkItem].self, from: data) else { return }
        links = decoded
    }

    private func saveLinks() {
        if let data = try? JSONEncoder().encode(links) {
            try? data.write(to: linkFile, options: .atomic)
        }
    }

    func addRemoteLink(name: String, address: String, image: String = "") {
        guard PXConfig.isPlayable(address) else {
            PXHUDCenter.shared.show(.error, "地址无法播放")
            return
        }
        let item = PXLinkItem(name: name.isEmpty ? address : name, address: address, image: image)
        links.insert(item, at: 0)
        saveLinks()
        PXHUDCenter.shared.show(.success, "已添加")
    }

    func removeLink(_ item: PXLinkItem) {
        links.removeAll { $0.id == item.id }
        saveLinks()
    }
}
