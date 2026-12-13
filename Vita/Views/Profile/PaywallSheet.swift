import SwiftUI

/// Shown when the free AI logs run out (never during onboarding): subscribe, or bring your own key.
struct PaywallSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var showKey = false
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Keep AI food logging").font(.system(size: 28, weight: .bold))
                Text(state.freeAILogsLeft == 0 ? "Your free AI logs are used up. Without AI, Vita uses its built-in food list."
                                               : "Get accurate calories and macros for anything you eat.")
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
                    Label("Unlimited AI meal logging", systemImage: "checkmark").font(.system(size: 15))
                    Label("No key or setup needed", systemImage: "checkmark").font(.system(size: 15))
                    Button {
                        Task { if await state.pro.purchase() { await state.refreshAIStatus(); dismiss() } }
                    } label: {
                        if state.pro.purchasing { ProgressView().tint(Palette.onInk) } else { Text("Subscribe") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(state.pro.product == nil || state.pro.purchasing)
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Button { withAnimation { showKey.toggle() } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Use your own OpenAI key").font(.system(size: 16, weight: .semibold))
                                Text("Free in Vita · you pay OpenAI directly").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                            }
                            Spacer()
                            Image(systemName: showKey ? "chevron.up" : "chevron.down").foregroundStyle(Palette.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    if showKey {
                        SecureField("sk-...", text: $key)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Palette.surface))
                        Button("Save key") { state.openAIKey = key.trimmingCharacters(in: .whitespaces); dismiss() }
                            .font(.system(size: 15, weight: .semibold))
                            .disabled(!key.hasPrefix("sk-"))
                    }
                }
            }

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
