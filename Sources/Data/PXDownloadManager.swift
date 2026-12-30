import Foundation
import AVFoundation

/// 下载中心：直链走 URLSession（支持断点续传），HLS 走 AVAssetDownloadURLSession。
final class PXDownloadManager: NSObject, ObservableObject {
    static let shared = PXDownloadManager()

    @Published private(set) var records: [PXDownloadRecord] = []
    @Published var parallelLimit: Int = 2

    private var session: URLSession!
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var resumeData: [String: Data] = [:]
    private var hlsTasks: [String: AVAssetDownloadTask] = [:]
    private lazy var hlsSession: AVAssetDownloadURLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "com.sameplayer.hls")
        return AVAssetDownloadURLSession(configuration: config,
                                         assetDownloadDelegate: self,
                                         delegateQueue: .main)
    }()

    private let fileURL = PXConfig.Directory.support.appendingPathComponent("downloads.json")

    private override init() {
        super.init()
        let config = URLSessionConfiguration.background(withIdentifier: "com.sameplayer.direct")
        config.isDiscretionary = false
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([PXDownloadRecord].self, from: data) else { return }
        records = decoded
    }

    func reload() {
        load()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    @discardableResult
    func start(title: String, urlString: String) -> PXDownloadRecord? {
        let trimmed = urlString.trimmed
        guard let url = URL(string: trimmed), !url.isFileURL else {
            PXHUDCenter.shared.show(.error, "下载地址无效")
            return nil
        }
        if records.contains(where: { $0.remoteURL == trimmed && $0.state == "running" }) {
            PXHUDCenter.shared.show(.info, "该地址正在下载")
            return nil
        }

        let isHLS = url.pathExtension.lowercased() == "m3u8" || trimmed.contains(".m3u8")
        var record = PXDownloadRecord(title: title.isEmpty ? url.lastPathComponent : title,
                                      remoteURL: trimmed,
                                      isHLS: isHLS)
        record.state = "running"
        records.insert(record, at: 0)
        persist()

        if isHLS {
            downloadHLS(record: record, url: url)
        } else {
            downloadDirect(record: record, url: url)
        }
        return record
    }

    private func downloadDirect(record: PXDownloadRecord, url: URL) {
        let task = session.downloadTask(with: url)
        task.taskDescription = record.id
        tasks[record.id] = task
        task.resume()
        PXHUDCenter.shared.show(.info, "已加入下载队列")
    }

    private func downloadHLS(record: PXDownloadRecord, url: URL) {
        let asset = AVURLAsset(url: url)
        guard let task = hlsSession.makeAssetDownloadTask(asset: asset,
                                                          assetTitle: record.title,
                                                          assetArtworkData: nil,
                                                          options: [AVAssetDownloadTaskMinimumRequiredMediaBitrateKey: 2_000_000]) else {
            PXHUDCenter.shared.show(.error, "无法创建 HLS 下载任务")
            return
        }
        task.taskDescription = record.id
        hlsTasks[record.id] = task
        task.resume()
        PXHUDCenter.shared.show(.info, "HLS 下载已开始")
    }

    func pause(_ record: PXDownloadRecord) {
        if let task = tasks[record.id] {
            task.cancel { [weak self] data in
                guard let self else { return }
                if let data { self.resumeData[record.id] = data }
                self.update(record.id) { $0.state = "paused" }
            }
        } else if let task = hlsTasks[record.id] {
            task.cancel()
            update(record.id) { $0.state = "paused" }
        }
    }

    func resume(_ record: PXDownloadRecord) {
        if record.isHLS {
            if let url = URL(string: record.remoteURL) {
                downloadHLS(record: record, url: url)
            }
            return
        }
        let task: URLSessionDownloadTask?
        if let data = resumeData[record.id] {
            task = session.downloadTask(withResumeData: data)
        } else {
            task = session.downloadTask(with: URL(string: record.remoteURL) ?? URL(fileURLWithPath: "/"))
        }
        if let task {
            task.taskDescription = record.id
            tasks[record.id] = task
            task.resume()
        }
        update(record.id) { $0.state = "running" }
    }

    func remove(_ record: PXDownloadRecord) {
        tasks[record.id]?.cancel()
        hlsTasks[record.id]?.cancel()
        if let local = record.localURL {
            try? FileManager.default.removeItem(at: local)
        }
        records.removeAll { $0.id == record.id }
        persist()
        PXLibraryStore.shared.reload()
    }

    func removeAllFinished() {
        for record in records where record.state == "finished" {
            remove(record)
        }
    }

    private func update(_ id: String, mutate: (inout PXDownloadRecord) -> Void) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        mutate(&records[index])
        persist()
    }
}

extension PXDownloadManager: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription,
              let index = records.firstIndex(where: { $0.id == id }) else { return }
        let ext = URL(string: records[index].remoteURL)?.pathExtension ?? "mp4"
        let name = records[index].title.replacingOccurrences(of: "/", with: "_")
        let fileName = ext.isEmpty ? name : "\(name).\(ext)"
        let destination = PXConfig.Directory.downloads.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.moveItem(at: location, to: destination)
            records[index].localPath = destination.path
            records[index].state = "finished"
            records[index].receivedBytes = records[index].totalBytes
            PXHUDCenter.shared.show(.success, "下载完成：\(fileName)")
        } catch {
            records[index].state = "failed"
            records[index].errorText = error.localizedDescription
        }
        tasks[id] = nil
        persist()
        PXLibraryStore.shared.reload()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription else { return }
        update(id) { record in
            record.receivedBytes = totalBytesWritten
            if totalBytesExpectedToWrite > 0 { record.totalBytes = totalBytesExpectedToWrite }
            record.state = "running"
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription, let error else { return }
        update(id) { record in
            record.state = "failed"
            record.errorText = error.localizedDescription
        }
        tasks[id] = nil
    }
}

extension PXDownloadManager: AVAssetDownloadDelegate {
    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                    didLoad totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = assetDownloadTask.taskDescription else { return }
        update(id) { record in
            record.receivedBytes = totalBytesWritten
            if totalBytesExpectedToWrite > 0 { record.totalBytes = totalBytesExpectedToWrite }
            record.state = "running"
        }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = assetDownloadTask.taskDescription else { return }
        update(id) { record in
            record.localPath = location.path
            record.state = "finished"
        }
        hlsTasks[id] = nil
        PXHUDCenter.shared.show(.success, "HLS 下载完成")
        PXLibraryStore.shared.reload()
    }

}