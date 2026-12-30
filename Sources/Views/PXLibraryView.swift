import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

struct PXLibraryView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case local = "本地"
        case downloads = "下载"
        case shots = "截图"
        case records = "录像"
        case links = "收藏"

        var id: String { rawValue }
    }

    @ObservedObject private var library = PXLibraryStore.shared
    @ObservedObject private var downloads = PXDownloadManager.shared
    @State private var tab: Tab = .local
    @State private var showImporter = false
    @State private var showLinkSheet = false
    @State private var linkName = ""
    @State private var linkAddress = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("分类", selection: $tab) {
                    ForEach(Tab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                content
            }
            .navigationTitle("媒体库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showImporter = true
                        } label: { Label("从文件导入", systemImage: "folder") }

                        Button {
                            linkName = ""
                            linkAddress = ""
                            showLinkSheet = true
                        } label: { Label("添加播放地址", systemImage: "link") }

                        Button {
                            library.reload()
                        } label: { Label("刷新列表", systemImage: "arrow.clockwise") }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.movie, .video, .audio, .image, .data],
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    for url in urls {
                        do { try library.importFile(from: url) }
                        catch { PXHUDCenter.shared.show(.error, "导入失败：\(error.localizedDescription)") }
                    }
                case .failure(let error):
                    PXHUDCenter.shared.show(.error, "导入失败：\(error.localizedDescription)")
                }
            }
            .sheet(isPresented: $showLinkSheet) {
                NavigationStack {
                    Form {
                        TextField("名称（可留空）", text: $linkName)
                        TextField("播放地址", text: $linkAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                    .navigationTitle("添加播放地址")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showLinkSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                library.addRemoteLink(name: linkName.trimmed, address: linkAddress.trimmed)
                                showLinkSheet = false
                            }
                        }
                    }
                }
                .presentationDetents([.height(240)])
            }
            .onAppear { library.reload() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .local:
            fileList(library.media, empty: "还没有本地视频，点右上角从“文件”导入。")
        case .shots:
            fileList(library.captures, empty: "播放时点“截图”，画面会保存在这里。")
        case .records:
            fileList(library.recordings, empty: "播放时点“录像”，片段会保存在这里。")
        case .downloads:
            downloadList
        case .links:
            linkList
        }
    }

    private func fileList(_ files: [PXLocalFile], empty: String) -> some View {
        Group {
            if files.isEmpty {
                PXEmptyState(icon: "tray", title: "空空如也", message: empty)
            } else {
                List {
                    ForEach(files) { file in
                        Button {
                            play(file)
                        } label: {
                            HStack(spacing: 10) {
                                PXFileThumbnail(file: file)
                                    .frame(width: 74, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(file.name).font(.subheadline).lineLimit(1)
                                    Text("\(file.sizeText) · \(PXFormatter.date.string(from: file.modified))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "play.circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                play(file)
                            } label: { Label("播放", systemImage: "play.fill") }

                            Button {
                                PXShare.present(url: file.url)
                            } label: { Label("分享 / 导出", systemImage: "square.and.arrow.up") }

                            if file.kind == .image {
                                Button {
                                    PXCapture.saveToAlbum(file.url)
                                } label: { Label("保存到相册", systemImage: "photo") }
                            }

                            Button {
                                PXAlert.prompt(title: "重命名", placeholder: "新名称", initial: file.name) { name in
                                    library.rename(file, to: name)
                                }
                            } label: { Label("重命名", systemImage: "pencil") }

                            Button {
                                PXAlert.confirm(title: "删除", message: file.name, confirmTitle: "删除") { ok in
                                    if ok { library.delete(file) }
                                }
                            } label: { Label("删除", systemImage: "trash") }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private var downloadList: some View {
        Group {
            if downloads.records.isEmpty {
                PXEmptyState(icon: "arrow.down.circle", title: "没有下载任务",
                             message: "在首页条目上长按 → “下载到本地”，或者从脚本里调用下载。")
            } else {
                List {
                    ForEach(downloads.records) { record in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(record.title).font(.subheadline).lineLimit(1)
                                Spacer()
                                Text(stateText(record))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if record.state == "finished" {
                                Text(record.localPath.isEmpty ? "已保存" : URL(fileURLWithPath: record.localPath).lastPathComponent)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                ProgressView(value: record.progress)
                                HStack {
                                    Text("\(Int(record.progress * 100))%")
                                    Spacer()
                                    Text(PXFormatter.bytes.string(fromByteCount: record.receivedBytes))
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if record.state == "finished", let local = record.localURL {
                                PXPlaybackManager.shared.open(url: local, title: record.title)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                downloads.remove(record)
                            } label: { Label("删除", systemImage: "trash") }

                            if record.state == "running" {
                                Button {
                                    downloads.pause(record)
                                } label: { Label("暂停", systemImage: "pause") }
                                .tint(.orange)
                            } else if record.state == "paused" || record.state == "failed" {
                                Button {
                                    downloads.resume(record)
                                } label: { Label("继续", systemImage: "play") }
                                .tint(.green)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private var linkList: some View {
        Group {
            if library.links.isEmpty {
                PXEmptyState(icon: "link", title: "没有收藏的地址",
                             message: "手动输入的播放地址会保存在本地，不做任何上传。")
            } else {
                List {
                    ForEach(library.links) { item in
                        Button {
                            guard let url = URL(string: item.address) else { return }
                            PXPlaybackManager.shared.open(url: url, title: item.name, artwork: item.image)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name).font(.subheadline).lineLimit(1)
                                Text(item.address).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) {
                                library.removeLink(item)
                            } label: { Label("删除", systemImage: "trash") }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func play(_ file: PXLocalFile) {
        if file.kind == .image {
            PXShare.present(url: file.url)
            return
        }
        PXPlaybackManager.shared.open(url: file.url, title: file.name)
    }

    private func stateText(_ record: PXDownloadRecord) -> String {
        switch record.state {
        case "running": return record.isHLS ? "HLS 下载中" : "下载中"
        case "paused": return "已暂停"
        case "finished": return "已完成"
        case "failed": return "失败"
        default: return "等待中"
        }
    }
}

struct PXFileThumbnail: View {
    let file: PXLocalFile
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.tertiarySystemFill)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: file.kind == .image ? "photo" : "film")
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            guard file.kind == .video, image == nil else {
                if file.kind == .image { image = UIImage(contentsOfFile: file.url.path) }
                return
            }
            image = await PXThumbnailGenerator.generate(for: file.url)
        }
    }
}

enum PXThumbnailGenerator {
    static let cache = NSCache<NSString, UIImage>()

    static func generate(for url: URL, seconds: Double = 3) async -> UIImage? {
        if let cached = cache.object(forKey: url.absoluteString as NSString) { return cached }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 200)
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        return await withCheckedContinuation { continuation in
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, cgImage, _, _, _ in
                guard let cgImage else {
                    continuation.resume(returning: nil)
                    return
                }
                let image = UIImage(cgImage: cgImage)
                cache.setObject(image, forKey: url.absoluteString as NSString)
                continuation.resume(returning: image)
            }
        }
    }
}
