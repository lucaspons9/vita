import SwiftUI

/// Say (or type) several dishes at once; each becomes its own saved dish with an AI estimate.
/// Free for everyone: it uses the free dish estimate, not the Pro meal logger.
struct VoiceDishesSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    private struct Draft: Identifiable {
        var id = UUID()
        var dish: Dish
    }

    @State private var speech = SpeechRecognizer()
    @State private var typed = ""
    @State private var typing = false
    @State private var analyzing = false
    @State private var drafts: [Draft] = []
    @FocusState private var fieldFocused: Bool

    private var currentText: String {
        (typing ? typed : speech.transcript).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !drafts.isEmpty {
                    review
                } else if analyzing {
                    VStack(spacing: 16) {
                        ProgressView().controlSize(.large)
                        Text("Estimating your dishes…").foregroundStyle(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    recorder
                }
            }
            .background(Palette.background)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { speech.stop(); dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .onDisappear { speech.stop() }
    }

    // MARK: Recorder

    private var recorder: some View {
        VStack(spacing: 24) {
            Text(speech.isRecording ? "Listening…" : "Which dishes?")
                .font(.system(size: 28, weight: .bold))
                .padding(.top, 20)
            Spacer()
            if typing {
                TextField("e.g. Oatmeal with banana, ham sandwich, lentil soup", text: $typed, axis: .vertical)
                    .font(.system(size: 22, weight: .medium))
                    .multilineTextAlignment(.center)
                    .focused($fieldFocused)
                    .padding(.horizontal, 28)
            } else {
                Text(speech.transcript.isEmpty ? "“Oatmeal with banana, then a ham sandwich, then lentil soup”" : speech.transcript)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(speech.transcript.isEmpty ? Palette.secondary.opacity(0.6) : Palette.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button {
                    if speech.isRecording { speech.stop() } else { Task { await speech.start() } }
                } label: {
                    ZStack {
                        Circle().fill(Palette.ink.opacity(0.08))
                            .frame(width: 150, height: 150)
                            .scaleEffect(speech.isRecording ? 1 + speech.level * 0.15 : 0.9)
                        Circle().fill(speech.isRecording ? Palette.food : Palette.ink)
                            .frame(width: 104, height: 104)
                        Image(systemName: speech.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(speech.isRecording ? Color.white : Palette.onInk)
                    }
                    .animation(.easeOut(duration: 0.12), value: speech.level)
                }
                .buttonStyle(PressableStyle())
            }
            if let error = speech.errorMessage {
                Text(error).font(.system(size: 14)).foregroundStyle(Palette.protein)
                    .multilineTextAlignment(.center).padding(.horizontal, 28)
            }
            Text("Separate dishes with “then” or a comma.")
                .font(.system(size: 13)).foregroundStyle(Palette.secondary)
            Spacer()
            Button(typing ? "Use voice instead" : "Type instead") {
                speech.stop()
                withAnimation { typing.toggle() }
                fieldFocused = typing
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Palette.secondary)
        }
        .foregroundStyle(Palette.ink)
    }

    // MARK: Review

    private var review: some View {
        List {
            Section {
                ForEach($drafts) { $draft in
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Dish", text: $draft.dish.name)
                            .font(.system(size: 17, weight: .semibold))
                        HStack {
                            Text("\(draft.dish.calories) kcal · \(draft.dish.protein) g protein")
                                .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                            Spacer()
                            Picker("Usually for", selection: $draft.dish.meal) {
                                ForEach(MealType.allCases) { Text($0.title).tag($0) }
                            }
                            .labelsHidden()
                        }
                    }
                }
                .onDelete { drafts.remove(atOffsets: $0) }
            } header: {
                Text(drafts.count == 1 ? "1 dish" : "\(drafts.count) dishes")
            } footer: {
                Text("Swipe to remove one. You can fine-tune the numbers later in My dishes.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private var bottomBar: some View {
        if !drafts.isEmpty {
            Button(drafts.count == 1 ? "Save dish" : "Save \(drafts.count) dishes", action: save)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 22).padding(.bottom, 8)
        } else if !analyzing {
            Button("Add dishes", action: analyze)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(currentText.isEmpty)
                .padding(.horizontal, 22).padding(.bottom, 8)
        }
    }

    // MARK: Actions

    /// "oatmeal, then a ham sandwich and lentil soup" → ["oatmeal", "a ham sandwich and lentil soup"].
    /// "and" alone is left alone so "ham and cheese sandwich" stays one dish; the review step lets you fix a miss.
    static func split(_ text: String) -> [String] {
        var parts = [text]
        for sep in ["\n", ";", ",", " then ", " also ", " next ", " plus ", " después ", " luego ", " y luego "] {
            parts = parts.flatMap { $0.replacingOccurrences(of: sep, with: "\u{1}", options: .caseInsensitive).components(separatedBy: "\u{1}") }
        }
        let junk = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".:-"))
        return parts.compactMap { part in
            var t = part.trimmingCharacters(in: junk)
            for lead in ["and ", "then ", "y "] where t.lowercased().hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
            t = t.trimmingCharacters(in: junk)
            return t.isEmpty ? nil : t.prefix(1).uppercased() + t.dropFirst()
        }
    }

    private func analyze() {
        let names = Self.split(currentText).prefix(8).map { String($0.prefix(Dish.nameLimit)) }
        guard !names.isEmpty else { return }
        speech.stop()
        fieldFocused = false
        withAnimation { analyzing = true }
        let defaultMeal = VoiceLogSheet.guessType(state.effectiveProfile)
        let transaction = state.pro.activeTransaction
        Task {
            // One free dish estimate per name, in parallel, keeping the order they were said in.
            let results = await withTaskGroup(of: (Int, FoodAnalysis).self) { group in
                for (i, name) in names.enumerated() {
                    group.addTask { (i, await FoodAnalyzer.estimateDish(name, transaction: transaction)) }
                }
                var out: [(Int, FoodAnalysis)] = []
                for await r in group { out.append(r) }
                return out.sorted { $0.0 < $1.0 }
            }
            let made = results.map { i, r -> Draft in
                var dish = Dish(name: names[i], meal: r.type ?? defaultMeal)
                dish.calories = r.items.reduce(0) { $0 + $1.calories }
                dish.protein = r.items.reduce(0) { $0 + $1.protein }
                dish.carbs = r.items.reduce(0) { $0 + $1.carbs }
                dish.fat = r.items.reduce(0) { $0 + $1.fat }
                dish.healthScore = r.healthScore
                return Draft(dish: dish)
            }
            withAnimation(.smooth) { drafts = made; analyzing = false }
        }
    }

    private func save() {
        for d in drafts {
            var dish = d.dish
            dish.name = dish.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !dish.name.isEmpty else { continue }
            state.dishes.append(dish)
        }
        dismiss()
    }
}
