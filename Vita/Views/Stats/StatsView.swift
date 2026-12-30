import SwiftUI

/// Stats: how each area is going, how they relate, and the one thing to work on.
struct StatsView: View {
    @Environment(AppState.self) private var state
    @State private var period = StatsPeriod.week
    @State private var coach: CoachEntry?
    @Namespace private var coachZoom

    var body: some View {
        let days = StatsData.days(state)
        let goals = state.insightGoals
        let focus = Insights.focus(days, goals: goals, today: .now)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    SegmentedToggle(options: StatsPeriod.allCases.map { ($0, $0.title) }, selection: $period)

                    StatsTitle("Progress")
                    ProgressCard(days: days, goals: goals, period: period)

                    StatsTitle("Patterns", trailing: "30 days")
                    PatternsCard(patterns: Insights.patterns(days, goals: goals, today: .now)
                        // Recovery already counts sleep in, so it would only "discover" itself.
                        .filter { $0.metric != .recovery })

                    StatsTitle("Work on this")
                    FocusCard(focus: focus)

                    if let line = GoingWell.line(days, goals: goals, skipping: focus?.pillar) {
                        StatsTitle("Going well")
                        GoingWellCard(line: line)
                    }

                    StatsTitle("Long term")
                    LongTermCard(days: days, bandPaired: state.bandPaired)

                    Color.clear.frame(height: 16)
                }
                .padding(.horizontal, 20)
                .foregroundStyle(Palette.ink)
            }
            .background(Palette.background)
            .safeAreaInset(edge: .top, spacing: 0) { StatusBarShield() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                AskBar { coach = $0 }
                    .coachZoomSource(coachZoom)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sensoryFeedback(.selection, trigger: period)
        .sheet(item: $coach) { entry in
            CoachChatView(startRecording: entry == .voice, focusInput: entry == .typing)
                .coachZoomDestination(coachZoom)
        }
    }

    private var header: some View {
        HStack {
            Text("Stats").font(.system(size: 28, weight: .bold))
            Spacer()
            NavigationLink {
                GoalsView().toolbar(.visible, for: .navigationBar)
            } label: {
                Label("Goals", systemImage: "target")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Capsule().fill(Palette.card))
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("stats-goals")
        }
        .padding(.top, 12)
    }
}

/// How the ask bar was tapped.
private enum CoachEntry: String, Identifiable {
    case typing, voice
    var id: String { rawValue }
}

/// The chat bar above the bottom menu, always there while scrolling.
private struct AskBar: View {
    var open: (CoachEntry) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button { open(.typing) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold))
                    Text("Ask about your stats").font(.system(size: 16))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Palette.secondary)
                .padding(.leading, 18)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ask-stats")

            Button { open(.voice) } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.onInk)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Palette.ink))
                    .padding(6)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Ask by voice")
        }
        .vitaGlass(in: Capsule())
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }
}

/// The chat grows out of the bar (iOS 18+; a plain sheet before).
private extension View {
    @ViewBuilder
    func coachZoomSource(_ namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            matchedTransitionSource(id: "coach", in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func coachZoomDestination(_ namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            navigationTransition(.zoom(sourceID: "coach", in: namespace))
        } else {
            self
        }
    }
}
