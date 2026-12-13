import SwiftUI

/// Vita Pro paywall: voice food logging (with AI calories and macros) is only available with the subscription.
struct PaywallSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Log meals by voice").font(.system(size: 28, weight: .bold))
                Text("Say what you ate and Vita works out the calories and macros. Part of Vita Pro.")
                    .font(.system(size: 15)).foregroundStyle(Palette.secondary)
            }
            .padding(.top, 28)

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Vita Pro").font(.system(size: 19, weight: .bold))
                        Spacer()
                        Text("\(state.pro.product?.displayPrice ?? "€4.99") / month").font(.system(size: 15, weight: .semibold))
                    }
                    Label("Dictate what you ate, several meals at once", systemImage: "mic.fill").font(.system(size: 15))
                    Label("AI calories and macros for any dish", systemImage: "sparkles").font(.system(size: 15))
                    Label("Works in your language", systemImage: "globe").font(.system(size: 15))
                    Button {
                        Task { if await state.pro.purchase() { dismiss() } }
                    } label: {
                        if state.pro.purchasing { ProgressView().tint(Palette.onInk) } else { Text("Subscribe") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(state.pro.product == nil || state.pro.purchasing)
                    if let error = state.pro.lastError {
                        Text(error).font(.system(size: 13)).foregroundStyle(Palette.protein)
                    }
                }
            }

            Text("Without Pro you can still type meals; Vita matches them against its built-in food list.")
                .font(.system(size: 13)).foregroundStyle(Palette.secondary)

            Spacer(minLength: 0)
            HStack {
                Button("Restore purchases") { Task { await state.pro.restore(); if state.pro.isPro { dismiss() } } }
                Spacer()
                Button("Not now") { dismiss() }
            }
            .font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.secondary)
            HStack(spacing: 4) {
                Text("Renews monthly until cancelled in Settings.")
                Link("Terms", destination: Links.terms).underline()
                Text("·")
                Link("Privacy", destination: Links.privacy).underline()
            }
            .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22).padding(.bottom, 8)
        .onAppear { appeared = true }
        .sensoryFeedback(.warning, trigger: appeared)
        .task { await state.pro.load() }
    }
}
