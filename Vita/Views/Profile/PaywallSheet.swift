import SwiftUI

/// AI features: voice food logging with AI calories and macros. Two ways in: the monthly subscription, or your own
/// OpenAI API key (OwnKeyView).
struct PaywallSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var appeared = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("AI features").font(.system(size: 28, weight: .bold))
                        Text("Say what you ate and Vita works out the calories and macros.")
                            .font(.system(size: 15)).foregroundStyle(Palette.secondary)
                    }
                    .padding(.top, 28)

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Dictate what you ate, several meals at once", systemImage: "mic.fill")
                        Label("AI calories and macros for any dish", systemImage: "sparkles")
                        Label("Works in your language", systemImage: "globe")
                    }
                    .font(.system(size: 15))

                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("Subscribe").font(.system(size: 19, weight: .bold))
                                Spacer()
                                Text("\(state.pro.product?.displayPrice ?? "€4.99") / month").font(.system(size: 15, weight: .semibold))
                            }
                            Text("Nothing to set up. Renews monthly until cancelled in Settings.")
                                .font(.system(size: 14)).foregroundStyle(Palette.secondary)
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

                    Card {
                        NavigationLink {
                            OwnKeyView { dismiss() }
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Use your own OpenAI key").font(.system(size: 17, weight: .semibold))
                                    Text("Free in Vita. OpenAI bills your account for what you use.")
                                        .font(.system(size: 14)).foregroundStyle(Palette.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Palette.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    Text("Without AI features you can still type meals; Vita matches them against its built-in food list.")
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                .padding(.horizontal, 22)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    HStack {
                        Button("Restore purchases") { Task { await state.pro.restore(); if state.pro.isPro { dismiss() } } }
                        Spacer()
                        Button("Not now") { dismiss() }
                    }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.secondary)
                    HStack(spacing: 4) {
                        Link("Terms", destination: Links.terms).underline()
                        Text("·")
                        Link("Privacy", destination: Links.privacy).underline()
                    }
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                .padding(.horizontal, 22).padding(.vertical, 8)
                .background(Palette.background)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .foregroundStyle(Palette.ink)
        .onAppear { appeared = true }
        .sensoryFeedback(.warning, trigger: appeared)
        .task { await state.pro.load() }
    }
}
