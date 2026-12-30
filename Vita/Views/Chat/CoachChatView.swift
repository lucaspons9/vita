import SwiftUI

/// The coach: ask about your own data, typing or talking. A sheet from Home; Stats shows it in place.
struct CoachChatView: View {
    private let focusInput: Bool

    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var askAI = false
    @State private var showPaywall = false
    @FocusState private var focused: Bool
    @State private var didAutoFocus = false

    private var chat: CoachChat { .shared }

    init(focusInput: Bool = false) {
        self.focusInput = focusInput
    }

    private var allowed: Bool { state.aiConsent && state.aiHealthConsent }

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
        }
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
        CoachMessages { send($0) }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    CoachDisclaimer()
                    AskBar(draft: $draft, focused: $focused) { send($0, audio: $1) }
                        // As the sheet appears, so the keyboard comes up with it rather than after.
                        .onAppear {
                            guard focusInput, !didAutoFocus else { return }
                            didAutoFocus = true
                            focused = true
                        }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
    }

    private func send(_ text: String?, audio: Data? = nil) {
        if text != nil { draft = "" }
        Task {
            // Not sent: put it back to try again.
            if await !chat.send(text, audio: audio, state: state), let text, draft.isEmpty { draft = text }
        }
    }
}

/// The questions and answers, with a few to start from.
struct CoachMessages: View {
    var ask: (String) -> Void

    private var chat: CoachChat { .shared }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 10) {
                    if chat.messages.isEmpty, !chat.thinking { suggestions }
                    ForEach(chat.messages) { bubble($0) }
                    if chat.thinking {
                        TypingDots()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity)
                    }
                    if let error = chat.error {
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
        }
        .sensoryFeedback(.impact(weight: .light), trigger: chat.messages.count)
    }

    private var suggestions: some View {
        VStack(spacing: 8) {
            ForEach(["How did I sleep this week?", "What should I work on?", "How active have I been?"], id: \.self) { question in
                Button { ask(question) } label: {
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
}

/// Three dots in an answer bubble while the reply is on its way.
private struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    // Each dot brightens a little after the one before it.
                    let wave = reduceMotion ? 0 : max(0, sin((time / 1.2 - Double(i) * 0.16) * 2 * .pi))
                    Circle()
                        .fill(Palette.ink)
                        .frame(width: 7, height: 7)
                        .opacity(0.3 + 0.6 * wave)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.card))
        .accessibilityElement()
        .accessibilityLabel("Writing a reply")
    }
}

struct CoachDisclaimer: View {
    var body: some View {
        Text("AI can be wrong. Not medical advice.")
            .font(.system(size: 11))
            .foregroundStyle(Palette.secondary)
    }
}

// MARK: Ask bar

/// The bar you ask the coach from. The same view on Stats and in the chat.
struct AskBar: View {
    static let height: CGFloat = 52

    @Binding var draft: String
    var focused: FocusState<Bool>.Binding
    /// Set while the coach can't answer yet: any tap goes here instead.
    var onLocked: (() -> Void)?
    /// A typed question, or a recorded one.
    var send: (String?, Data?) -> Void

    @Environment(AppState.self) private var state
    @State private var recorder = AudioRecorder()

    private var chat: CoachChat { .shared }
    private var typed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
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
                .frame(minHeight: Self.height)
            } else {
                TextField("Ask about your stats", text: $draft,
                          prompt: Text("Ask about your stats").foregroundStyle(Palette.secondary), axis: .vertical)
                    .lineLimit(1...4)
                    .focused(focused)
                    .font(.system(size: 16))
                    .padding(.leading, 18)
                    .padding(.trailing, 8)
                    .padding(.vertical, 14)
                    .frame(minHeight: Self.height)
                    // The padding around the text takes the tap too.
                    .contentShape(Rectangle())
                    .onTapGesture { focused.wrappedValue = true }
                    .accessibilityIdentifier("ask-stats")
            }

            if recorder.isRecording {
                circleButton("stop.fill", label: "Stop and send", action: sendRecording)
            } else if typed.isEmpty {
                circleButton("mic.fill", label: "Ask by voice", action: record)
            } else {
                circleButton("arrow.up", label: "Send") { if !typed.isEmpty { send(typed, nil) } }
            }
        }
        // A capsule at one line; it keeps its corners as the text grows.
        // Interactive: the glass swells under the finger, before the keyboard starts to move.
        .vitaGlass(in: RoundedRectangle(cornerRadius: Self.height / 2, style: .circular), interactive: true)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        .overlay {
            if let onLocked {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: onLocked)
            }
        }
        .onAppear { recorder.onLimit = { sendRecording() } }
        .onDisappear { recorder.cancel() }
        .onChange(of: recorder.errorMessage) { _, message in
            if let message { chat.report(message) }
        }
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.onInk)
                .frame(width: 40, height: 40)
                .background(Circle().fill(chat.thinking ? Palette.disabled : Palette.ink))
                .padding(6)
        }
        .buttonStyle(PressableStyle())
        .disabled(chat.thinking)
        .accessibilityLabel(label)
    }

    private func record() {
        guard !chat.thinking else { return }
        if state.voiceDemo { send(nil, Data()); return }
        focused.wrappedValue = false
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
        send(nil, audio)
    }
}
