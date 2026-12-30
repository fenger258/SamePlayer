import Foundation

final class PXScriptStore: ObservableObject {
    static let shared = PXScriptStore()

    @Published private(set) var scripts: [PXScript] = []
    @Published var refreshingID: String?
    @Published var lastError: String?

    private let queue = DispatchQueue(label: "com.sameplayer.scriptstore")

    private init() {
        load()
    }

    var current: PXScript? {
        if let id = PXSettings.shared.currentScriptID,
           let match = scripts.first(where: { $0.id == id }) {
            return match
        }
        return scripts.first
    }

    func bootstrapIfNeeded() {
        guard scripts.isEmpty else { return }
        var demo = PXScriptTemplate.demoScript
        demo.updatedAt = Date()
        scripts = [demo]
        save()
        PXSettings.shared.currentScriptID = demo.id
    }

    private func load() {
        guard let data = try? Data(contentsOf: PXConfig.Directory.scriptIndexFile),
              let decoded = try? JSONDecoder().decode([PXScript].self, from: data) else { return }
        scripts = decoded
    }

    func save() {
        let snapshot = scripts
        let url = PXConfig.Directory.scriptIndexFile
        queue.async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    @discardableResult
    func add(name: String, url: String = "", code: String = "") -> PXScript {
        let script = PXScript(name: name.isEmpty ? "未命名脚本" : name, url: url, code: code)
        scripts.append(script)
        save()
        if PXSettings.shared.currentScriptID == nil {
            PXSettings.shared.currentScriptID = script.id
        }
        return script
    }

    func update(_ script: PXScript) {
        guard let index = scripts.firstIndex(where: { $0.id == script.id }) else { return }
        var copy = script
        copy.updatedAt = Date()
        scripts[index] = copy
        save()
        PXiCloud.shared.pushScripts(scripts)
    }

    func delete(_ script: PXScript) {
        scripts.removeAll { $0.id == script.id }
        if PXSettings.shared.currentScriptID == script.id {
            PXSettings.shared.currentScriptID = scripts.first?.id
        }
        save()
        PXiCloud.shared.pushScripts(scripts)
    }

    func duplicate(_ script: PXScript) {
        var copy = script
        copy.id = UUID().uuidString
        copy.name += " 副本"
        copy.updatedAt = Date()
        scripts.append(copy)
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        scripts.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func addFromRemote(_ urlString: String) {
        let trimmed = urlString.trimmed
        guard trimmed.isWebLink else {
            lastError = "链接无效"
            PXHUDCenter.shared.show(.error, "链接无效")
            return
        }
        Task {
            do {
                let code = try await PXNetwork.fetchString(trimmed)
                await MainActor.run {
                    let name = URL(string: trimmed)?.deletingPathExtension().lastPathComponent ?? "远程脚本"
                    let script = add(name: name, url: trimmed, code: code)
                    PXSettings.shared.currentScriptID = script.id
                    PXHUDCenter.shared.show(.success, "脚本已添加")
                }
            } catch {
                await MainActor.run {
                    lastError = error.localizedDescription
                    PXHUDCenter.shared.show(.error, "下载失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func refresh(_ script: PXScript) {
        guard script.url.isWebLink else {
            PXHUDCenter.shared.show(.info, "该脚本没有远程地址")
            return
        }
        refreshingID = script.id
        Task {
            do {
                let code = try await PXNetwork.fetchString(script.url)
                await MainActor.run {
                    var copy = script
                    copy.code = code
                    update(copy)
                    refreshingID = nil
                    PXHUDCenter.shared.show(.success, "已更新：\(code.count) 字符")
                }
            } catch {
                await MainActor.run {
                    refreshingID = nil
                    PXHUDCenter.shared.show(.error, "更新失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func refreshAll() {
        for script in scripts where script.url.isWebLink {
            refresh(script)
        }
    }
}
