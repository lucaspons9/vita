import Foundation
import Observation
import StoreKit

/// The AI features subscription (product id kept from when it was called Vita Pro): monthly, auto-renewing. One of
/// the two ways to log food by voice and get AI estimates, the other being your own OpenAI key (AppState.ownOpenAIKey);
/// the server checks the signed transaction before calling the AI, so the app-side check is only for the UI.
@MainActor
@Observable
final class ProStore {
    static let productID = "com.lucaspons.vita.pro.monthly"

    var product: Product?
    /// Signed StoreKit 2 transaction of the active subscription; the server verifies it.
    private(set) var activeTransaction: String?
    var purchasing = false
    /// Last purchase or store problem, shown in the paywall.
    var lastError: String?
    var isPro: Bool { activeTransaction != nil || demoPro }
    /// `-voiceDemo` (screenshots): show the Pro screens without a subscription. Nothing reaches the server.
    var demoPro = false

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            // Renewals, purchases made elsewhere, refunds and Ask to Buy approvals.
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    func load() async {
        if product == nil {
            do {
                product = try await Product.products(for: [Self.productID]).first
                if product == nil { lastError = "The subscription isn't available right now. Try again later." }
                else { lastError = nil }
            } catch {
                lastError = "Couldn't reach the App Store. Check your connection."
            }
        }
        await refresh()
    }

    /// Current entitlements only include subscriptions that are active (or in a billing grace period).
    func refresh() async {
        var jws: String?
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil,
               (t.expirationDate ?? .distantFuture) > .now {
                jws = result.jwsRepresentation
            }
        }
        activeTransaction = jws
    }

    @discardableResult
    func purchase() async -> Bool {
        guard let product, !purchasing else { return false }
        purchasing = true
        lastError = nil
        defer { purchasing = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let t)):
                await t.finish()
                await refresh()
            case .success(.unverified):
                lastError = "The App Store couldn't verify this purchase."
            case .pending:
                lastError = "Your purchase is waiting for approval."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            lastError = "The purchase didn't go through. Please try again."
        }
        return isPro
    }

    func restore() async {
        lastError = nil
        do { try await AppStore.sync() } catch { lastError = "Couldn't restore purchases. Please try again." }
        await refresh()
        if !isPro, lastError == nil { lastError = "No active AI features subscription found for this Apple ID." }
    }
}
