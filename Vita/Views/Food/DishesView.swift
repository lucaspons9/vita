import SwiftUI

/// The food log: dictate what you ate, or tap one of your dishes.
struct FoodLogSheet: View {
    @Environment(AppState.self) private var state
    var day: Date = .now
    @State private var mode = 0

    var body: some View {
        VStack(spacing: 0) {
            SegmentedToggle(options: [(0, "Dictate"), (1, "My dishes")], selection: $mode)
                .padding(.horizontal, 20)
                .padding(.top, 16)
            if mode == 0 {
                VoiceLogSheet(day: day)
            } else {
                DishPickerView(day: day)
            }
        }
        .background(Palette.background)
        .onAppear { mode = state.dishes.isEmpty ? 0 : 1 }
    }
}

/// Your dishes by meal; tap to log on `day`, tap again to remove.
struct DishPickerView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    var day: Date = .now

    var body: some View {
        NavigationStack {
            List {
                if state.dishes.isEmpty {
                    Section {
                        Text("Add the dishes you eat most. Then logging them is one tap, here or from the My dishes widget.")
                            .foregroundStyle(Palette.secondary)
                        NavigationLink("Add your first dish") { DishesView() }
                    }
                }
                ForEach(MealType.allCases) { meal in
                    let list = state.dishes.filter { $0.fits(meal) }
                    if !list.isEmpty {
                        Section(meal.title) {
                            ForEach(list) { dish in
                                let logged = state.isLogged(dish, as: meal, on: day)
                                Button { state.toggle(dish, as: meal, on: day) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(dish.name).font(.system(size: 16, weight: .medium))
                                            Text("\(dish.calories) kcal · \(dish.protein) g protein")
                                                .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: logged ? "checkmark.circle.fill" : "plus.circle")
                                            .font(.system(size: 22))
                                            .foregroundStyle(logged ? Palette.food : Palette.secondary.opacity(0.6))
                                    }
                                    .foregroundStyle(Palette.ink)
                                    .contentShape(Rectangle())
                                }
                                .sensoryFeedback(.selection, trigger: logged)
                            }
                        }
                    }
                }
            }
            .navigationTitle(Calendar.current.isDateInToday(day) ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
                if !state.dishes.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink("Edit") { DishesView() }
                    }
                }
            }
        }
    }
}

private struct DictationRun: Identifiable { let id = UUID() }

/// You → My dishes: add, edit and remove the dishes you eat often.
struct DishesView: View {
    @Environment(AppState.self) private var state
    @State private var editing: Dish?
    /// "Dictate your dishes": the onboarding screen in a sheet, one server run per opening.
    @State private var dictation: DictationRun?
    @State private var showAvoid = false

    var body: some View {
        List {
            Section {
                Button { dictation = DictationRun() } label: {
                    Label("Dictate your dishes", systemImage: "mic.fill")
                }
                .accessibilityIdentifier("dictate-dishes")
            } footer: {
                Text("Say the dishes you usually eat and we'll add them for you.")
            }
            ForEach(MealType.allCases) { meal in
                let list = state.dishes.filter { $0.fits(meal) }
                if !list.isEmpty {
                    Section(meal.title) {
                        ForEach(list) { dish in
                            Button { editing = dish } label: {
                                LabeledContent {
                                    Text("\(dish.calories) kcal")
                                } label: {
                                    Text(dish.name)
                                    if dish.widgetName != dish.name { Text("On the widget: \(dish.widgetName)") }
                                }
                                .foregroundStyle(Palette.ink)
                            }
                        }
                        .onDelete { offsets in
                            let ids = offsets.map { list[$0].id }
                            state.dishes.removeAll { ids.contains($0.id) }
                        }
                    }
                }
            }
            Section {
                if !state.profile.avoidFoods.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(state.profile.avoidFoods, id: \.self) { food in
                            FoodChip(name: food) {
                                withAnimation { state.profile.avoidFoods.removeAll { $0 == food } }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Button { showAvoid = true } label: {
                    Label(state.profile.avoidFoods.isEmpty ? "Dictate foods you don't eat" : "Add more by voice",
                          systemImage: "mic.fill")
                }
                .accessibilityIdentifier("dictate-avoid")
            } header: {
                Text("Foods you don't eat")
            } footer: {
                Text("Allergies, diets or dislikes. Next up never suggests them.")
            }
            Section {
                Button("Add a dish", systemImage: "plus") { editing = Dish(name: "", meal: .breakfast) }
            } footer: {
                Text("Pick which meals and dishes the My dishes widget shows by long-pressing it and choosing Edit Widget.")
            }
        }
        .navigationTitle("My dishes")
        .sheet(isPresented: $showAvoid) { AvoidFoodsSheet() }
        .sheet(item: $dictation) { run in
            DishesStep(progress: nil, session: run.id, skipTitle: "Not now",
                       back: { dictation = nil }, next: { dictation = nil })
                .padding(.top, 12)
                .background(Palette.background)
        }
        .sheet(item: $editing) { dish in
            DishEditor(dish: dish) { saved in
                if let i = state.dishes.firstIndex(where: { $0.id == saved.id }) {
                    state.dishes[i] = saved
                } else {
                    state.dishes.append(saved)
                }
            }
        }
    }
}

/// Name a dish, estimate it once with the food AI, and adjust the numbers if you like.
struct DishEditor: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State var dish: Dish
    var onSave: (Dish) -> Void
    @State private var estimating = false
    @State private var askAI = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Ham and cheese sandwich", text: $dish.name, axis: .vertical)
                        .onChange(of: dish.name) { _, new in
                            if new.count > Dish.nameLimit { dish.name = String(new.prefix(Dish.nameLimit)) }
                        }
                    TextField("Short name for the widget (optional)", text: Binding(
                        get: { dish.shortName ?? "" },
                        set: { dish.shortName = $0.isEmpty ? nil : String($0.prefix(Dish.shortNameLimit)) }))
                    Picker("Usually for", selection: $dish.meal) {
                        ForEach(MealType.allCases) { Text($0.title).tag($0) }
                    }
                    .onChange(of: dish.meal) { _, new in if dish.alsoMeal == new { dish.alsoMeal = nil } }
                    Picker("Also for", selection: $dish.alsoMeal) {
                        Text("Nothing else").tag(MealType?.none)
                        ForEach(MealType.allCases.filter { $0 != dish.meal }) { Text($0.title).tag(MealType?.some($0)) }
                    }
                } footer: {
                    Text(dish.name.count > Dish.shortNameLimit && (dish.shortName ?? "").isEmpty
                         ? "Long names are cut on the widget. A short name like \"Sandwich\" fits better."
                         : "Up to \(Dish.nameLimit) characters; short names up to \(Dish.shortNameLimit).")
                }
                Section {
                    if estimating {
                        HStack { ProgressView(); Text("Estimating…").foregroundStyle(.secondary) }
                    } else {
                        Button(dish.calories > 0 ? "Estimate again" : "Estimate calories and macros", systemImage: "sparkles") {
                            // Asked once; after "Don't allow" the built-in food list estimates it.
                            if state.shouldAskAI { askAI = true } else { Task { await estimate() } }
                        }
                        .disabled(dish.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    number("Calories", $dish.calories, "kcal")
                    number("Protein", $dish.protein, "g")
                    number("Carbs", $dish.carbs, "g")
                    number("Fat", $dish.fat, "g")
                } footer: {
                    VStack(alignment: .leading, spacing: 10) {
                        if state.aiDeclined {
                            AIOffNote {
                                if !dish.name.trimmingCharacters(in: .whitespaces).isEmpty { Task { await estimate() } }
                            }
                        }
                        Text("Describe it the way you'd say it, with amounts if you know them: \"two slices of bread, ham, cheese\".")
                    }
                }
            }
            .aiConsentAlert(isPresented: $askAI, state: state) { Task { await estimate() } }
            .navigationTitle(dish.name.isEmpty ? "New dish" : "Dish")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        dish.name = dish.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        dish.shortName = dish.shortName?.trimmingCharacters(in: .whitespaces)
                        if dish.shortName?.isEmpty == true { dish.shortName = nil }
                        onSave(dish)
                        dismiss()
                    }
                    .disabled(dish.name.trimmingCharacters(in: .whitespaces).isEmpty || dish.calories <= 0 || estimating)
                }
            }
        }
    }

    private func number(_ title: String, _ value: Binding<Int>, _ unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }

    private func estimate() async {
        estimating = true
        // AI estimate for everyone (free users included); no AI features needed to add dishes.
        let result = await state.estimateDish(dish.name)
        let items = result.items
        if !items.isEmpty {
            dish.calories = items.reduce(0) { $0 + $1.calories }
            dish.protein = items.reduce(0) { $0 + $1.protein }
            dish.carbs = items.reduce(0) { $0 + $1.carbs }
            dish.fat = items.reduce(0) { $0 + $1.fat }
            dish.healthScore = result.healthScore
        }
        estimating = false
    }
}
