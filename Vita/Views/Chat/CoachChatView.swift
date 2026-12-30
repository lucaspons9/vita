import SwiftUI

/// The coach: ask about your own data, typing or talking. Presented as a sheet from Stats and from Home.
struct CoachChatView: View {
    /// Start listening as soon as it opens (the mic on the ask bar).
    private let startRecording: Bool
    private let focusInput: Bool

    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var recorder = AudioRecorder()
    @State private var askAI = false
    @State private var showPaywall = false
    @FocusState private var focused: Bool
    @State private var didAutoFocus = false

    private var chat: CoachChat { .shared }

    init(startRecording: Bool = false, focusInput: Bool = false) {
        self.startRecording = startRecording
        self.focusInput = focusInput
    }

    private var allowed: Bool { state.aiConsent && state.aiHealthConsent }
    private var ready: Bool { state.aiUnlocked && allowed }

    var body: some View {
        NavigationStack {
            Group {
                if !state.aiUnlocked {
                    gate(title: "Ask about your stats",
                         text: "The coach needs AI features: the subscription, or your own OpenAI key.",
                         button: "See AI features") { showPaywall = true }
                } else if !allowed {
                    gate(title: "Use your data to answer?",
                         text: "To answer, Vita sends your question and a summary of your health data to OpenAI. Your name is never sent.",
                         button: "Continue", privacy: true) { askAI = true }
                } else {
                    conversation
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background)
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
        .foregroundStyle(Palette.ink)
        .sheet(isPresented: $showPaywall) { PaywallSheet() }
        .aiConsentAlert(isPresented: $askAI, state: state) {}
        .onAppear {
            chat.prepare(for: state)
            chat.report(nil)
            recorder.onLimit = { sendRecording() }
        }
        .task {
            guard ready, startRecording else { return }
            // After the sheet has settled.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            toggleRecording()
        }
        .onDisappear { recorder.cancel() }
    }

    private func gate(title: String, text: String, button: String, privacy: Bool = false,
                      action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 24, weight: .semibold))
                .frame(width: 58, height: 58)
                .background(Circle().fill(Palette.card))
            Text(title).font(.system(size: 22, weight: .bold))
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
                .multilineTextAlignment(.center)
            Button(button, action: action)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 8)
            if privacy {
                Link("Privacy policy", destination: Links.privacy)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .padding(.horizontal, 32)
    }

    // MARK: Conversation

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 10) {
                    if chat.messages.isEmpty, !chat.thinking { suggestions }
                    ForEach(chat.messages) { bubble($0) }
                    if chat.thinking {
                        ProgressView()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 6)
                    }
                    if let error = chat.error ?? recorder.errorMessage {
                        Text(error)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Palette.protein)
                            .multilineTextAlignment(.center)
                            .padding(.top, 4)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("end") }
            .onChange(of: chat.messages.count) { _, _ in withAnimation(.smooth) { proxy.scrollTo("end") } }
            .onChange(of: chat.thinking) { _, _ in withAnimation(.smooth) { proxy.scrollTo("end") } }
            .safeAreaInset(edge: .bottom) { inputBar }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: chat.messages.count)
    }

    private var suggestions: some View {
        VStack(spacing: 8) {
            ForEach(["How did I sleep this week?", "What should I work on?", "How active have I been?"], id: \.self) { question in
                Button { send(question) } label: {
                    Text(question)
                        .font(.system(size: 14.5, weight: .medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Capsule().fill(Palette.card))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.top, 40)
    }

    private func bubble(_ message: ChatMessage) -> some View {
        let mine = message.role == .user
        return Text(message.text)
            .font(.system(size: 15.5))
            .foregroundStyle(mine ? Palette.onInk : Palette.ink)
            .textSelection(.enabled)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18).fill(mine ? Palette.ink : Palette.card))
            .padding(mine ? .leading : .trailing, 40)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    /// The same bar as on Stats, so tapping it there only seems to lift it above the keyboard.
    private var inputBar: some View {
        VStack(spacing: 6) {
            // Above the bar, so nothing sits between it and the keyboard.
            Text("AI can be wrong. Not medical advice.")
                .font(.system(size: 11))
                .foregroundStyle(Palette.secondary)
            HStack(alignment: .bottom, spacing: 0) {
                if recorder.isRecording {
                    HStack(spacing: 8) {
                        Circle().fill(Palette.protein).frame(width: 8, height: 8)
                            .scaleEffect(1 + recorder.level)
                        Text("Listening… \(Duration.seconds(recorder.elapsed).formatted(.time(pattern: .minuteSecond)))")
                            .monospacedDigit()
                        Spacer()
                        Button("Cancel") { recorder.cancel() }
                            .foregroundStyle(Palette.secondary)
                    }
                    .font(.system(size: 16))
                    .padding(.leading, 18)
                    .padding(.trailing, 8)
                    .frame(minHeight: AskBarStyle.height)
                } else {
                    TextField("Ask about your stats", text: $draft,
                              prompt: Text("Ask about your stats").foregroundStyle(Palette.secondary), axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focused)
                        .font(.system(size: 16))
                        .padding(.leading, 18)
                        .padding(.trailing, 8)
                        .padding(.vertical, 14)
                        .frame(minHeight: AskBarStyle.height)
                        // As the sheet appears, so the keyboard comes up with it rather than after.
                        .onAppear {
                            guard focusInput, !didAutoFocus else { return }
                            didAutoFocus = true
                            focused = true
                        }
                }

                if typed.isEmpty || recorder.isRecording {
                    circleButton(recorder.isRecording ? "stop.fill" : "mic.fill",
                                 label: recorder.isRecording ? "Stop and send" : "Ask by voice", action: toggleRecording)
                } else {
                    circleButton("arrow.up", label: "Send") { send(typed) }
                }
            }
            .askBarStyle()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            AskBarCircle(symbol: symbol, color: chat.thinking ? Palette.disabled : Palette.ink)
        }
        .buttonStyle(PressableStyle())
        .disabled(chat.thinking)
        .accessibilityLabel(label)
    }

    // MARK: Sending

    private var typed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send(_ text: String) {
        guard ready, !chat.thinking, !text.isEmpty else { return }
        draft = ""
        Task {
            // Not sent: put it back to try again.
            if await !chat.send(text, state: state), draft.isEmpty { draft = text }
        }
    }

    private func toggleRecording() {
        guard ready, !chat.thinking else { return }
        if state.voiceDemo { Task { await chat.send(nil, audio: Data(), state: state) }; return }
        if recorder.isRecording { sendRecording(); return }
        focused = false
        chat.report(nil)
        Task { _ = await recorder.start() }
    }

    private func sendRecording() {
        guard let audio = recorder.finish() else {
            // The recorder's own wording is about logging food.
            recorder.errorMessage = nil
            chat.report("That was too short. Try again.")
            return
        }
        Task { await chat.send(nil, audio: audio, state: state) }
    }
}

// MARK: Ask bar

/// The look of the bar you ask the coach from, shared by Stats and the chat.
struct AskBarStyle: ViewModifier {
    static let height: CGFloat = 52

    func body(content: Content) -> some View {
        content
            // A capsule at one line; it keeps its corners as the text grows.
            .vitaGlass(in: RoundedRectangle(cornerRadius: Self.height / 2, style: .circular))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }
}

extension View {
    func askBarStyle() -> some View { modifier(AskBarStyle()) }
}

/// The round button at the end of the bar.
struct AskBarCircle: View {
    var symbol: String
    var color = Palette.ink

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Palette.onInk)
            .frame(width: 40, height: 40)
            .background(Circle().fill(color))
            .padding(6)
    }
}
