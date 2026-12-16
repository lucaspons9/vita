import SwiftUI

/// My dishes → "Foods you don't eat": say them ("no pork, lactose intolerant, I hate mushrooms") and they come back as
/// small cards with just the name. Next up never suggests them. Free, on the daily dish counter.
struct AvoidFoodsSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case idle, recording, loading, results }

    @State private var phase: Phase = .idle
    @State private var recorder = AudioRecorder()
    @State private var found: [String] = []
    @State private var removed: Set<String> = []
    @State private var message: String?

    private var kept: [String] { found.filter { !removed.contains($0) } }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                VStack(spacing: 18) {
                    ProgressView().controlSize(.large)
                    Text("Reading your list").font(.system(size: 20, weight: .semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results: results
            case .idle, .recording: ask
            }
        }
        .padding(.top, 12)
        .background(Palette.background)
        .foregroundStyle(Palette.ink)
    }

    private var ask: some View {
        let recording = phase == .recording
        let secondary: (String, () -> Void)? = recording ? ("Cancel", { cancel() }) : ("Not now", { dismiss() })
        return OnboardingScaffold(
            title: "Foods you don't eat",
            subtitle: "Allergies, intolerances, diets or just dislikes. Next up will never suggest them.",
            progress: nil,
            buttonTitle: recording ? "Done" : "Start talking",
            back: { recorder.cancel(); dismiss() },
            next: { if recording { finish() } else { start() } },
            secondary: secondary
        ) {
            VStack(spacing: 22) {
                MicPulse(active: recording, level: recorder.level) {
                    if recording { finish() } else { start() }
                }
                if let message = message ?? recorder.errorMessage {
                    Text(message).font(.system(size: 15)).foregroundStyle(Palette.protein).multilineTextAlignment(.center)
                } else if !recording {
                    Text("“No pork or seafood, I'm lactose intolerant, and I hate mushrooms”")
                        .font(.system(size: 16)).italic()
                        .foregroundStyle(Palette.secondary)
                        .multilineTextAlignment(.center)
                }
                Label("Your recording is sent to OpenAI to understand it, and isn't stored.", systemImage: "lock.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .onAppear { recorder.onLimit = { finish() } }
    }

    private var results: some View {
        OnboardingScaffold(
            title: "Foods you don't eat",
            subtitle: "Tap any that's wrong to leave it out.",
            progress: nil,
            buttonTitle: kept.isEmpty ? "Done" : "Add \(kept.count)",
            back: { dismiss() },
            next: { state.addAvoidFoods(kept); dismiss() },
            secondary: ("Record again", { withAnimation(.smooth) { phase = .idle } })
        ) {
            ScrollView {
                FlowLayout(spacing: 8) {
                    ForEach(found, id: \.self) { food in
                        let on = !removed.contains(food)
                        Button {
                            if on { removed.insert(food) } else { removed.remove(food) }
                        } label: {
                            FoodChip(name: food, selected: on)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .sensoryFeedback(.selection, trigger: removed)
        }
    }

    private func start() {
        message = nil
        if state.voiceDemo { send(Data()); return }
        Task { if await recorder.start() { withAnimation(.smooth) { phase = .recording } } }
    }

    private func cancel() {
        recorder.cancel()
        withAnimation(.smooth) { phase = .idle }
    }

    private func finish() {
        guard phase == .recording else { return }
        guard let audio = recorder.finish() else { withAnimation(.smooth) { phase = .idle }; return }
        send(audio)
    }

    private func send(_ audio: Data) {
        withAnimation(.smooth) { phase = .loading }
        Task {
            let result = await state.avoidFoods(audio: audio)
            withAnimation(.smooth) {
                switch result {
                case .ok(let foods):
                    found = foods
                    removed = []
                    phase = .results
                case .noFood:
                    message = "I didn't catch any foods. Try again, e.g. “no pork, no gluten”."
                    phase = .idle
                case .dailyLimit:
                    message = "That's enough for today. Try again tomorrow."
                    phase = .idle
                case .unavailable:
                    message = "Couldn't reach Vita. Check your connection and try again."
                    phase = .idle
                }
            }
        }
    }
}

/// A small card with just a food's name.
struct FoodChip: View {
    var name: String
    var selected = true
    var onRemove: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "nosign").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.protein)
            Text(name).font(.system(size: 15, weight: .medium)).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name)")
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.leading, 11).padding(.trailing, onRemove == nil ? 12 : 6)
        .frame(height: 34)
        .background(Capsule().fill(Palette.surface))
        .overlay(Capsule().stroke(selected ? Palette.stroke : Palette.stroke.opacity(0.5), lineWidth: 1))
        .opacity(selected ? 1 : 0.4)
    }
}

/// Lays its views out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing
            row = max(row, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = max(row, s.height)
        }
    }
}
