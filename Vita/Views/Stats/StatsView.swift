import SwiftUI

/// Stats: takeaways when you ask, each area as a picture, and what goes with what.
struct StatsView: View {
    @Environment(AppState.self) private var state
    @State private var period = StatsPeriod.week
    /// The coach, shown over the stats so the bar stays put.
    @State private var chatting = false
    @State private var showGate = false
    @State private var draft = ""
    @FocusState private var typing: Bool

    private var chat: CoachChat { .shared }
    private var takeaways: Takeaways { .shared }
    private var ready: Bool { state.aiUnlocked && state.aiConsent && state.aiHealthConsent }

    var body: some View {
        let days = StatsData.days(state)
        let goals = state.insightGoals
        let series = StatsArea.allCases.map { StatsData.series(days, area: $0, period: period, goals: goals) }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    SegmentedToggle(options: StatsPeriod.allCases.map { ($0, $0.title) }, selection: $period)

                    ForEach(series, id: \.area) { s in
                        NavigationLink {
                            AreaHistoryView(area: s.area, period: period)
                        } label: {
                            AreaCard(series: s, period: period, bandPaired: state.bandPaired)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityIdentifier("progress-\(s.area.rawValue)")
                    }

                    StatsTitle("What we noticed")
                    PatternsCard(patterns: Insights.patterns(days, goals: goals, today: .now),
                                 nights: days.filter { $0.sleepHours > 0 }.count)

                    Color.clear.frame(height: 16)
                }
                .padding(.horizontal, 20)
                .foregroundStyle(Palette.ink)
            }
            .background(Palette.background)
            .safeAreaInset(edge: .top, spacing: 0) { StatusBarShield() }
            .overlay {
                if chatting {
                    coachLayer.transition(.opacity)
                } else if typing {
                    // A tap outside puts the keyboard away.
                    Color.clear.contentShape(Rectangle()).onTapGesture { typing = false }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 6) {
                    if chatting {
                        CoachDisclaimer()
                    } else if let error = chat.error, ready {
                        Text(error).font(.system(size: 13)).foregroundStyle(Palette.protein)
                    }
                    AskBar(draft: $draft, focused: $typing,
                           onLocked: ready ? nil : { showGate = true }) { ask($0, audio: $1) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(chatting ? .hidden : .visible, for: .tabBar)
        }
        .sensoryFeedback(.selection, trigger: period)
        .sheet(isPresented: $showGate) { CoachChatView() }
        .onAppear { chat.prepare(for: state) }
    }

    /// Opens the coach and has it give the takeaways.
    private func openTakeaways(fresh: Bool = false) {
        guard ready else {
            showGate = true
            return
        }
        typing = false
        withAnimation(.smooth(duration: 0.45)) { chatting = true }
        Task { await chat.takeaways(for: state, fresh: fresh) }
    }

    private var coachLayer: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Coach").font(.system(size: 17, weight: .semibold))
                HStack {
                    Button {
                        typing = false
                        withAnimation(.smooth) { chatting = false }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 44, height: 44)
                            .vitaGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    Spacer()
                    if takeaways.saved(for: state) != nil, ready {
                        Button("Redo takeaways") { openTakeaways(fresh: true) }
                            .font(.system(size: 14, weight: .semibold))
                            .frame(minHeight: 44)
                            .disabled(chat.thinking)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            CoachMessages { ask($0) }
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.background)
    }

    /// Puts the keyboard away and opens the coach with the question on top.
    private func ask(_ text: String?, audio: Data? = nil) {
        typing = false
        if text != nil { draft = "" }
        chat.report(nil)
        withAnimation(.smooth(duration: 0.45)) { chatting = true }
        Task {
            // Not sent: put it back to try again.
            if await !chat.send(text, audio: audio, state: state), let text, draft.isEmpty { draft = text }
        }
    }

    private var header: some View {
        HStack {
            Text("Stats").font(.system(size: 28, weight: .bold))
            Spacer()
            Button { openTakeaways() } label: {
                Text("Generate takeaways")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Capsule().fill(Palette.card))
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("stats-takeaways")
        }
        .padding(.top, 12)
    }
}
