import Foundation

final class PXHistoryStore: ObservableObject {
    static let shared = PXHistoryStore()

    @Published private(set) var records: [PXHistoryRecord] = []

    private let file = PXConfig.Directory.historyFile

    private init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder().decode([PXHistoryRecord].self, from: data) else { return }
        records = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func record(title: String, address: String, image: String, scriptID: String) {
        if let index = records.firstIndex(where: { $0.address == address }) {
            records[index].title = title
            records[index].updatedAt = Date()
        } else {
            var item = PXHistoryRecord()
            item.title = title
            item.address = address
            item.image = image
            item.scriptID = scriptID
            records.insert(item, at: 0)
        }
        if records.count > 200 { records.removeLast(records.count - 200) }
        persist()
    }

    func updatePosition(address: String, position: Double, duration: Double) {
        guard let index = records.firstIndex(where: { $0.address == address }) else { return }
        records[index].position = position
        records[index].duration = duration
        records[index].updatedAt = Date()
        persist()
    }

    func position(for address: String) -> Double {
        records.first(where: { $0.address == address })?.position ?? 0
    }

    func remove(_ record: PXHistoryRecord) {
        records.removeAll { $0.id == record.id }
        persist()
    }

    func clear() {
        records.removeAll()
        persist()
    }
}
