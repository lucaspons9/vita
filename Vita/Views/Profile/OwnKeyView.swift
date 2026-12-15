import SwiftUI

/// AI features with your own OpenAI API key instead of the subscription. The key stays in this iPhone's Keychain and
/// the iPhone calls OpenAI directly with it (OpenAIDirect): it never reaches Vita's server. OpenAI bills your account.
struct OwnKeyView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    /// Runs after a key is saved (the paywall closes itself).
    var onSaved: () -> Void

    init(onSaved: @escaping () -> Void = {}) { self.onSaved = onSaved }

    @State private var key = ""
    @State private var checking = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        Form {
            if let saved = state.ownOpenAIKey {
                Section {
                    LabeledContent("Your key", value: Self.masked(saved))
                    if let problem = state.ownKeyProblem {
                        Text(problem.message).font(.system(size: 13)).foregroundStyle(Palette.protein)
                    }
                    Button("Remove key", role: .destructive) { state.ownOpenAIKey = nil }
                } footer: {
                    if state.pro.isPro {
                        Text("You also have the subscription, so your key isn't used. Remove it, or keep it for if you cancel.")
                    }
                }
            }

            Section {
                SecureField("sk-…", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(save)
                Button(action: save) {
                    if checking { ProgressView() } else { Text(state.ownOpenAIKey == nil ? "Save key" : "Replace key") }
                }
                .disabled(trimmed.isEmpty || checking)
                if let error {
                    Text(error).font(.system(size: 13)).foregroundStyle(Palette.protein)
                }
            } header: {
                Text(state.ownOpenAIKey == nil ? "OpenAI API key" : "New key")
            } footer: {
                Text("Vita checks the key with OpenAI before saving it.")
            }

            Section {
                Link("Create a key at platform.openai.com", destination: URL(string: "https://platform.openai.com/api-keys")!)
            } header: {
                Text("How it works")
            } footer: {
                Text("""
                Voice logging and AI calories and macros work as with the subscription, without a daily limit. \
                OpenAI charges your account for what you use, usually well under a cent per meal; add credit in \
                your OpenAI billing settings.

                Your key is kept only in this iPhone's Keychain and goes straight to OpenAI: it never passes \
                through Vita's server. Tip: create a separate key for Vita and set a monthly spending limit in \
                your OpenAI account. You can remove it here at any time.
                """)
            }
        }
        .navigationTitle("Use your own key")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = state.ownOpenAIKey == nil }
    }

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        let candidate = trimmed
        guard !candidate.isEmpty, !checking else { return }
        guard candidate.hasPrefix("sk-") else { error = "OpenAI keys start with “sk-”."; return }
        checking = true
        error = nil
        Task {
            let result = await OpenAIDirect.checkKey(candidate)
            checking = false
            switch result {
            case .ok:
                state.ownOpenAIKey = candidate
                key = ""
                focused = false
                onSaved()
            case .invalid:
                error = "OpenAI didn't accept this key. Copy it again from platform.openai.com."
            case .unreachable:
                error = "Couldn't check the key. Check your connection and try again."
            }
        }
    }

    /// "sk-…a1b2": enough to recognise it, not enough to use it.
    static func masked(_ key: String) -> String { "sk-…" + key.suffix(4) }
}
