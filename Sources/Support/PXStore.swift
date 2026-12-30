import Foundation
import StoreKit

/// 订阅（StoreKit 2）。产品 ID 需要在 App Store Connect 里创建后再填入。
final class PXStore: ObservableObject {
    static let shared = PXStore()

    enum Tier: String, CaseIterable, Identifiable {
        case month = "com.sameplayer.pro.month"
        case year = "com.sameplayer.pro.year"
        case twoYear = "com.sameplayer.pro.2year"
        case threeYear = "com.sameplayer.pro.3year"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .month: return "1 个月"
            case .year: return "1 年"
            case .twoYear: return "2 年"
            case .threeYear: return "3 年"
            }
        }
    }

    @Published private(set) var products: [Product] = []
    @Published private(set) var unlocked = false
    @Published private(set) var expiringText: String = "未开通"
    @Published var message: String?
    @Published var loading = false

    private var updatesTask: Task<Void, Never>?

    private init() {
        updatesTask = Task.detached { [weak self] in
            for await result in Transaction.currentEntitlements {
                if case .verified(let transaction) = result {
                    await MainActor.run {
                        self?.unlocked = transaction.revocationDate == nil
                        if let expiry = transaction.expirationDate {
                            self?.expiringText = "有效期至 \(PXFormatter.date.string(from: expiry))"
                        }
                    }
                }
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func load() {
        loading = true
        Task {
            do {
                let ids = Tier.allCases.map { $0.rawValue }
                let items = try await Product.products(for: ids)
                await MainActor.run {
                    self.products = items.sorted { $0.price < $1.price }
                    self.loading = false
                    if items.isEmpty {
                        self.message = "尚未在 App Store Connect 配置商品，当前为演示状态。"
                    }
                }
            } catch {
                await MainActor.run {
                    self.loading = false
                    self.message = "无法获取商品信息：\(error.localizedDescription)"
                }
            }
        }
    }

    func purchase(_ product: Product) {
        Task {
            do {
                let result = try await product.purchase()
                switch result {
                case .success(let verification):
                    if case .verified(let transaction) = verification {
                        await transaction.finish()
                        await MainActor.run {
                            self.unlocked = true
                            self.message = "购买成功"
                            PXHUDCenter.shared.show(.success, "已解锁")
                        }
                    }
                case .pending:
                    await MainActor.run { self.message = "购买待确认" }
                case .userCancelled:
                    await MainActor.run { self.message = "已取消" }
                @unknown default:
                    await MainActor.run { self.message = "未知结果" }
                }
            } catch {
                await MainActor.run { self.message = "购买失败：\(error.localizedDescription)" }
            }
        }
    }

    func restore() {
        Task {
            do {
                try await AppStore.sync()
                await MainActor.run {
                    self.message = "已同步购买记录"
                    PXHUDCenter.shared.show(.success, "已同步购买记录")
                }
            } catch {
                await MainActor.run { self.message = "恢复失败：\(error.localizedDescription)" }
            }
        }
    }
}
