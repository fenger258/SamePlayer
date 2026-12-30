import Foundation

enum PXProbeStatus: String {
    case unknown, checking, online, offline

    var title: String {
        switch self {
        case .unknown: return "未检测"
        case .checking: return "检测中"
        case .online: return "在线"
        case .offline: return "离线"
        }
    }
}

/// 在线状态探测：只做 HEAD 轻量请求，不下载任何内容。
final class PXOnlineProbe: ObservableObject {
    static let shared = PXOnlineProbe()

    @Published private(set) var statuses: [String: PXProbeStatus] = [:]
    @Published private(set) var lastRound: Date?

    private var refreshTimer: Timer?
    private var lastProbed: [String] = []

    private init() {}

    func status(for address: String) -> PXProbeStatus {
        statuses[address] ?? .unknown
    }

    func probe(_ addresses: [String], force: Bool = false) {
        guard PXSettings.shared.onlineProbe else { return }
        var targets: [String] = []
        for address in addresses where !address.isEmpty {
            if force || statuses[address] == nil || statuses[address] == .unknown {
                targets.append(address)
            }
        }
        guard !targets.isEmpty else { return }
        lastProbed = addresses
        for address in targets { statuses[address] = .checking }

        Task.detached(priority: .utility) {
            var index = 0
            while index < targets.count {
                let end = min(index + 6, targets.count)
                let slice = Array(targets[index..<end])
                await withTaskGroup(of: (String, Bool).self) { group in
                    for address in slice {
                        group.addTask {
                            let ok = await PXNetwork.probe(address)
                            return (address, ok)
                        }
                    }
                    for await pair in group {
                        await MainActor.run {
                            self.statuses[pair.0] = pair.1 ? .online : .offline
                        }
                    }
                }
                index = end
            }
            await MainActor.run { self.lastRound = Date() }
        }
    }

    func startAutoRefresh() {
        refreshTimer?.invalidate()
        let interval = max(PXSettings.shared.probeInterval, 60)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, !self.lastProbed.isEmpty else { return }
            self.probe(self.lastProbed, force: true)
        }
    }

    func reset() {
        statuses.removeAll()
        lastProbed.removeAll()
    }
}
