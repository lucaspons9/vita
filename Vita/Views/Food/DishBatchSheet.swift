import SwiftUI

/// My dishes → "Add several by voice": say the dishes you eat often in one go, the food AI splits and
/// estimates them, and you tick which ones to keep (all by default), fixing meals or numbers on the way.
struct DishBatchSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @State private var speech = SpeechRecognizer()
    @State private var typed = ""
    @State private var typing = false
    @State private var analyzing = false
    @State private var found: [Dish] = []
    @State private var selected: Set<UUID> = []
    @State private var reviewing = false
    @State private var editing: Dish?
    @State private var showPaywall = false
    @State private var micTaps = 0
    @State private var nothingFound = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if analyzing {
                    VStack(spacing: 16) {
                        ProgressView().controlSize(.large)
                        Text("Finding your dishes…").foregroundStyle(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if reviewing {
                    review
                } else {
                    recorder
                }
            }
            .background(Palette.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { speech.stop(); dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .sheet(item: $editing) { dish in
            DishEditor(dish: dish) { saved in
                if let i = found.firstIndex(where: { $0.id == saved.id }) { found[i] = saved }
                selected.insert(saved.id)
            }
        }
        .sheet(isPresented: $showPaywall) { PaywallSheet() }
        .onDisappear { speech.stop() }
    }

    // MARK: Recorder

    private var recorder: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text(speech.isRecording ? "Listening…" : "What do you usually eat?")
                    .font(.system(size: 28, weight: .bold))
                    .multilineTextAlignment(.center)
                Text("Say all your usual dishes in one go, by meal if you can. Vita splits them up and estimates each one.")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.top, 12)

            if typing {
                TextField("For breakfast, oatmeal with banana or toast with egg. Lunch is chicken and rice or a tuna salad…",
                          text: $typed, axis: .vertical)
                    .font(.system(size: 19, weight: .medium))
                    .lineLimit(4...12)
                    .focused($fieldFocused)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Palette.card))
                    .padding(.horizontal, 22)
                Spacer()
            } else {
                ScrollView {
                    Text(speech.transcript.isEmpty
                         ? "“For breakfast, oatmeal with banana or toast with egg. Lunch is chicken and rice or a tuna salad. Snacks: a yogurt or an apple.”"
                         : speech.transcript)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(speech.transcript.isEmpty ? Palette.secondary.opacity(0.6) : Palette.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity)
                        .animation(.smooth, value: speech.transcript)
                }
                .defaultScrollAnchor(.bottom)

                Button(action: toggleRecording) {
                    ZStack {
                        Circle().fill(Palette.ink.opacity(0.06))
                            .frame(width: 170, height: 170)
                            .scaleEffect(speech.isRecording ? 1 + speech.level * 0.25 : 0.85)
                        Circle().fill(speech.isRecording ? Palette.food : Palette.ink)
                            .frame(width: 96, height: 96)
                        Image(systemName: speech.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(speech.isRecording ? Color.white : Palette.onInk)
                    }
                    .animation(.easeOut(duration: 0.12), value: speech.level)
                    .animation(.smooth, value: speech.isRecording)
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.impact(weight: .medium), trigger: micTaps)
                .accessibilityLabel(speech.isRecording ? "Stop" : "Start dictating")
            }

            if let error = speech.errorMessage {
                Text(error).font(.system(size: 14)).foregroundStyle(Palette.protein).multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            } else if nothingFound {
                Text("Couldn't find dishes in that. Try naming them, like “oatmeal with banana”.")
                    .font(.system(size: 14)).foregroundStyle(Palette.protein).multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            if let left = state.freeAILogsLeft, left <= 10, !state.pro.isPro, !state.usesOwnKey {
                Button(left == 0 ? "Free AI logs used up · Get Vita Pro" : "\(left) free AI logs left · the whole list counts as one") {
                    showPaywall = true
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.secondary)
            }

            Button(typing ? "Use voice instead" : "Type instead") {
                speech.stop()
                withAnimation { typing.toggle() }
                fieldFocused = typing
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .padding(.bottom, 4)
        }
        .foregroundStyle(Palette.ink)
    }

    // MARK: Review

    private var existingNames: Set<String> { Set(state.dishes.map { $0.name.lowercased() }) }

    private var review: some View {
        List {
            Section {
                ForEach($found) { $dish in
                    DishBatchRow(dish: $dish,
                                 isSelected: selected.contains(dish.id),
                                 alreadySaved: existingNames.contains(dish.name.lowercased()),
                                 onToggle: { toggle(dish.id) },
                                 onEdit: { editing = dish })
                }
                .onDelete { offsets in
                    let ids = offsets.map { found[$0].id }
                    found.removeAll { ids.contains($0.id) }
                    selected.subtract(ids)
                }
            } header: {
                HStack {
                    Text("\(found.count) dish\(found.count == 1 ? "" : "es") found")
                    Spacer()
                    Button(selected.count == found.count ? "Select none" : "Select all") {
                        selected = selected.count == found.count ? [] : Set(found.map(\.id))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .textCase(nil)
                }
            } footer: {
                Text("Tap the meals a dish is for; it can be more than one. Tap a dish to fix its name or numbers.")
            }

            Section {
                Button("Say more dishes", systemImage: "mic") {
                    speech = SpeechRecognizer()
                    typed = ""
                    nothingFound = false
                    withAnimation { reviewing = false }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    // MARK: Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if analyzing {
            EmptyView()
        } else if reviewing {
            Button(selected.isEmpty ? "Select dishes to add" : "Add \(selected.count) dish\(selected.count == 1 ? "" : "es")", action: save)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(selected.isEmpty)
                .padding(.horizontal, 22).padding(.bottom, 8)
        } else {
            HStack(spacing: 12) {
                if !found.isEmpty {
                    Button("Back to list") { speech.stop(); withAnimation { reviewing = true } }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 8)
                }
                Button("Find my dishes", action: analyze)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(currentText.isEmpty)
            }
            .padding(.horizontal, 22).padding(.bottom, 8)
        }
    }

    // MARK: Actions

    private var currentText: String {
        (typing ? typed : speech.transcript).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func toggleRecording() {
        micTaps += 1
        nothingFound = false
        if speech.isRecording { speech.stop() } else { Task { await speech.start() } }
    }

    private func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func analyze() {
        let text = currentText
        guard !text.isEmpty else { return }
        speech.stop()
        fieldFocused = false
        nothingFound = false
        withAnimation { analyzing = true }
        Task {
            let (dishes, offerPro) = await state.analyzeDishes(text)
            let known = existingNames.union(found.map { $0.name.lowercased() })
            let fresh = dishes.filter { !found.map { $0.name.lowercased() }.contains($0.name.lowercased()) }
            withAnimation(.smooth) {
                found += fresh
                // Everything new is ticked, except dishes you already have.
                selected.formUnion(fresh.filter { !known.contains($0.name.lowercased()) }.map(\.id))
                analyzing = false
                if found.isEmpty { nothingFound = true } else { reviewing = true }
            }
            if offerPro { showPaywall = true }
        }
    }

    private func save() {
        let picked = found.filter { selected.contains($0.id) }
        guard !picked.isEmpty else { return }
        state.dishes.append(contentsOf: picked)
        dismiss()
    }
}

private struct DishBatchRow: View {
    @Binding var dish: Dish
    var isSelected: Bool
    var alreadySaved: Bool
    var onToggle: () -> Void
    var onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Button(action: onToggle) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24))
                        .foregroundStyle(isSelected ? Palette.food : Palette.secondary.opacity(0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSelected ? "Selected" : "Not selected")
                .accessibilityHint("Add \(dish.name) to My dishes")

                Button(action: onEdit) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dish.name)
                                .font(.system(size: 16, weight: .semibold))
                                .multilineTextAlignment(.leading)
                            Text("\(dish.calories) kcal · \(dish.protein) g protein · \(dish.carbs) g carbs · \(dish.fat) g fat")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.secondary)
                            if alreadySaved {
                                Text("Already in My dishes")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Palette.food)
                            }
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "pencil").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                    .foregroundStyle(Palette.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit name and numbers")
            }
            MealChips(meals: $dish.meals)
                .padding(.leading, 36)
        }
        .padding(.vertical, 4)
        .opacity(isSelected ? 1 : 0.55)
        .animation(.smooth(duration: 0.2), value: isSelected)
    }
}

/// Breakfast / Lunch / Dinner / Snack toggles; at least one stays on.
struct MealChips: View {
    @Binding var meals: [MealType]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MealType.allCases) { type in
                let on = meals.contains(type)
                Button {
                    if on {
                        if meals.count > 1 { meals.removeAll { $0 == type } }
                    } else {
                        meals.append(type)
                    }
                } label: {
                    Text(type.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(on ? Palette.onInk : Palette.ink)
                        .background(Capsule().fill(on ? Palette.ink : Palette.card))
                        .overlay(Capsule().stroke(on ? Color.clear : Palette.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: meals)
    }
}
