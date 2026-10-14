import Foundation
import Observation
import StoreKit

/// Vita Pro: monthly auto-renewing subscription that unlocks unlimited hosted food AI.
@MainActor
@Observable
final class ProStore {
    static let productID = "com.lucaspons.vita.pro.monthly"

    var product: Product?
    /// Signed StoreKit 2 transaction of the active subscription; the server verifies it.
    private(set) var activeTransaction: String?
    var purchasing = false
    var isPro: Bool { activeTransaction != nil }

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    func load() async {
        if product == nil { product = try? await Product.products(for: [Self.productID]).first }
        await refresh()
    }

    func refresh() async {
        var jws: String?
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                jws = result.jwsRepresentation
            }
        }
        activeTransaction = jws
    }

    @discardableResult
    func purchase() async -> Bool {
        guard let product, !purchasing else { return false }
        purchasing = true
        defer { purchasing = false }
        guard case .success(let result) = try? await product.purchase(), case .verified(let t) = result else { return false }
        await t.finish()
        await refresh()
        return isPro
    }

    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }
}
