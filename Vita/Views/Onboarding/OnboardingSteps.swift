import SwiftUI

// MARK: Welcome

struct WelcomeStep: View {
    var start: () -> Void
    @State private var appear = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                RingView(progress: appear ? 0.72 : 0, color: Palette.food, lineWidth: 18).frame(width: 230, height: 230)
                RingView(progress: appear ? 0.84 : 0, color: Palette.steps, lineWidth: 18).frame(width: 180, height: 180)
                RingView(progress: appear ? 0.9 : 0, color: Palette.sleep, lineWidth: 18).frame(width: 130, height: 130)
                VStack(spacing: 6) {
                    Image(systemName: "fork.knife").foregroundStyle(Palette.food)
                    Image(systemName: "figure.walk").foregroundStyle(Palette.steps)
                    Image(systemName: "moon.fill").foregroundStyle(Palette.sleep)
                }
                .font(.system(size: 15, weight: .semibold))
            }
            .animation(.smooth(duration: 1.4).delay(0.2), value: appear)
            Spacer()
            Text("Eat, move and sleep better.\nWithout thinking about it.")
                .font(.system(size: 34, weight: .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.ink)
                .padding(.bottom, 12)
            Text("Vita tells you what to do next, right when it matters.")
                .font(.system(size: 17))
                .foregroundStyle(Palette.secondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 36)
            Button("Get Started", action: start)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 22)
        .onAppear { appear = true }
    }
}

// MARK: Questions

struct SexStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void
    @State private var picked: Sex?

    var body: some View {
        OnboardingScaffold(title: "Choose your sex", subtitle: "This helps personalize your plan.",
                           progress: progress, canContinue: picked != nil, back: back, next: next) {
            VStack(spacing: 12) {
                ForEach(Sex.allCases) { sex in
                    OptionCard(symbol: sex.symbol, title: sex.title, selected: picked == sex) {
                        picked = sex
                        profile.sex = sex
                    }
                }
            }
        }
    }
}

struct BirthStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    var body: some View {
        OnboardingScaffold(title: "When were you born?",
                           subtitle: "Used to calculate your daily nutrition goals.",
                           progress: progress, back: back, next: next) {
            DatePicker("", selection: $profile.birthDate,
                       in: Date(timeIntervalSince1970: -2_200_000_000)...Date.now,
                       displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
        }
    }
}

struct HeightStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    var body: some View {
        OnboardingScaffold(title: "How tall are you?", progress: progress, back: back, next: next) {
            VStack(spacing: 28) {
                SegmentedToggle(options: [(false, "ft"), (true, "cm")], selection: $profile.usesMetric)
                    .frame(width: 200)
                if profile.usesMetric {
                    Picker("Height", selection: Binding(
                        get: { Int(profile.heightCm.rounded()) },
                        set: { profile.heightCm = Double($0) })) {
                        ForEach(120...220, id: \.self) { Text("\($0) cm").tag($0) }
                    }
                    .pickerStyle(.wheel)
                } else {
                    let totalInches = Int((profile.heightCm / 2.54).rounded())
                    HStack(spacing: 0) {
                        Picker("Feet", selection: Binding(
                            get: { totalInches / 12 },
                            set: { profile.heightCm = Double($0 * 12 + totalInches % 12) * 2.54 })) {
                            ForEach(4...7, id: \.self) { Text("\($0) ft").tag($0) }
                        }
                        .pickerStyle(.wheel)
                        Picker("Inches", selection: Binding(
                            get: { totalInches % 12 },
                            set: { profile.heightCm = Double((totalInches / 12) * 12 + $0) * 2.54 })) {
                            ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                        }
                        .pickerStyle(.wheel)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct WeightStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    private var display: Binding<Double> {
        Binding(
            get: { profile.usesMetric ? profile.weightKg : profile.weightKg * 2.20462 },
            set: { profile.weightKg = profile.usesMetric ? $0 : $0 / 2.20462 })
    }

    var body: some View {
        OnboardingScaffold(title: "What is your weight?",
                           subtitle: "Used to calculate your daily nutrition goals.",
                           progress: progress, back: back, next: next) {
            VStack(spacing: 36) {
                SegmentedToggle(options: [(false, "lbs"), (true, "kg")], selection: $profile.usesMetric)
                    .frame(width: 200)
                VStack(spacing: 4) {
                    Text("Current weight").font(.system(size: 16)).foregroundStyle(Palette.secondary)
                    Text(profile.usesMetric ? String(format: "%.1f kg", display.wrappedValue)
                                            : "\(Int(display.wrappedValue.rounded())) lbs")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.numericText())
                }
                RulerPicker(value: display,
                            range: profile.usesMetric ? 35...200 : 80...440,
                            step: profile.usesMetric ? 0.5 : 1)
                    .id(profile.usesMetric)
                    .padding(.horizontal, -22)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct GoalStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void
    @State private var picked: Goal?

    var body: some View {
        OnboardingScaffold(title: "What is your goal?",
                           subtitle: "This helps us generate your calorie plan.",
                           progress: progress, canContinue: picked != nil, back: back, next: next) {
            VStack(spacing: 12) {
                ForEach(Goal.allCases) { goal in
                    OptionCard(symbol: goal.symbol, title: goal.title, selected: picked == goal) {
                        picked = goal
                        profile.goal = goal
                    }
                }
            }
        }
    }
}

struct PaceStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    private var label: (String, String, Color) {
        switch profile.weeklyChangeKg {
        case ..<0.35: ("Slow", "Easy to stick with. Great for the long run.", Palette.steps)
        case ..<0.75: ("Recommended", "The best balance of results and comfort.", Palette.ink)
        default: ("Fast", "This pace moves quickly, staying consistent will be key.", Palette.food)
        }
    }

    var body: some View {
        let plan = Plan.make(for: profile, focusSleep: false)
        let perWeek = profile.usesMetric
            ? String(format: "%.1f kg", profile.weeklyChangeKg)
            : String(format: "%.1f lbs", profile.weeklyChangeKg * 2.20462)
        OnboardingScaffold(title: "How fast do you want to reach your goal?", progress: progress, back: back, next: next) {
            VStack(spacing: 28) {
                VStack(spacing: 6) {
                    Text(profile.goal == .lose ? "Weight loss per week" : "Weight gain per week")
                        .font(.system(size: 16)).foregroundStyle(Palette.ink)
                    Text(perWeek).font(.system(size: 40, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                }
                HStack {
                    paceIcon("tortoise.fill", "Slow", active: label.0 == "Slow")
                    Spacer()
                    paceIcon("hare.fill", "Recommended", active: label.0 == "Recommended")
                    Spacer()
                    paceIcon("bolt.fill", "Fast", active: label.0 == "Fast")
                }
                .padding(.horizontal, 8)
                Slider(value: $profile.weeklyChangeKg, in: 0.1...1.0, step: 0.1)
                    .tint(Palette.ink)
                    .sensoryFeedback(.selection, trigger: profile.weeklyChangeKg)
                VStack(alignment: .leading, spacing: 6) {
                    Text(label.1).font(.system(size: 15)).foregroundStyle(Palette.secondary)
                    Text("Daily calorie goal: \(plan.calories.formatted()) kcal")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(Palette.card))
            }
        }
    }

    private func paceIcon(_ symbol: String, _ title: String, active: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 26))
            Text(title).font(.system(size: 14, weight: .medium))
        }
        .foregroundStyle(active ? (title == "Fast" ? Palette.food : Palette.ink) : Palette.secondary.opacity(0.6))
        .animation(.snappy, value: active)
    }
}

struct ActivityStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    var body: some View {
        OnboardingScaffold(title: "How many workouts do you do per week?",
                           subtitle: "This calibrates your plan.",
                           progress: progress, back: back, next: next) {
            VStack(spacing: 12) {
                ForEach(Activity.allCases) { a in
                    OptionCard(symbol: a.symbol, title: a.title, subtitle: a.subtitle, selected: profile.activity == a) {
                        profile.activity = a
                    }
                }
            }
        }
    }
}

struct WorkoutGoalStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    private let options: [(Int, String, String)] = [
        (90, "figure.walk", "Light: a few walks"),
        (150, "figure.run", "Recommended by the WHO"),
        (200, "flame", "Active: most days"),
        (300, "flame.fill", "Very active"),
    ]

    var body: some View {
        let recommended = Plan.recommendedActiveMinutes(for: profile)
        let selected = profile.weeklyActiveGoal ?? recommended
        OnboardingScaffold(title: "How much do you want to move each week?",
                           subtitle: "Any workout counts: gym, a run, padel, a long walk. You can change it later.",
                           progress: progress, back: back, next: {
                               profile.weeklyActiveGoal = selected
                               next()
                           }) {
            VStack(spacing: 12) {
                ForEach(options, id: \.0) { minutes, symbol, subtitle in
                    OptionCard(symbol: symbol, title: "\(minutes) min",
                               subtitle: minutes == recommended ? "Suggested for you" : subtitle,
                               selected: selected == minutes) {
                        profile.weeklyActiveGoal = minutes
                    }
                }
            }
        }
    }
}

struct SleepScheduleStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    private func binding(_ keyPath: WritableKeyPath<UserProfile, Int>) -> Binding<Date> {
        Binding(get: { .todayAt(minutes: profile[keyPath: keyPath]) },
                set: { profile[keyPath: keyPath] = $0.minutesSinceMidnight })
    }

    var body: some View {
        OnboardingScaffold(title: "What does a normal day look like?",
                           subtitle: "We'll time your reminders around it.",
                           progress: progress, back: back, next: {
                               profile.breakfastMinutes = profile.wakeMinutes + 45
                               next()
                           }) {
            VStack(spacing: 12) {
                timeRow("sun.max.fill", "I wake up at", binding(\.wakeMinutes))
                timeRow("moon.fill", "I go to bed at", binding(\.bedMinutes))
                timeRow("fork.knife", "I have lunch at", binding(\.lunchMinutes))
                timeRow("moon.stars.fill", "I have dinner at", binding(\.dinnerMinutes))
            }
        }
    }

    private func timeRow(_ symbol: String, _ title: String, _ date: Binding<Date>) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Palette.card))
            Text(title).font(.system(size: 17, weight: .medium))
            Spacer()
            DatePicker("", selection: date, displayedComponents: .hourAndMinute).labelsHidden()
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.stroke))
    }
}

struct PriorityStep: View {
    @Binding var profile: UserProfile
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    var body: some View {
        OnboardingScaffold(title: "What do you want to improve most?",
                           subtitle: "You can change this anytime.",
                           progress: progress, back: back, next: next) {
            VStack(spacing: 12) {
                ForEach(Priority.allCases) { p in
                    OptionCard(symbol: p.symbol, title: p.title, selected: profile.priority == p) {
                        profile.priority = p
                    }
                }
            }
        }
    }
}

// MARK: Permissions

struct HealthStep: View {
    @Environment(AppState.self) private var state
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    var body: some View {
        OnboardingScaffold(title: "Connect to Apple Health",
                           subtitle: "Vita reads your steps and sleep so you never have to log them.",
                           progress: progress, buttonTitle: "Connect Apple Health",
                           back: back,
                           next: { Task { await state.connectHealth(); next() } },
                           secondary: ("Not now", next)) {
            HealthIllustration().frame(maxWidth: .infinity)
        }
    }
}

struct HealthIllustration: View {
    @State private var appear = false

    var body: some View {
        ZStack {
            Circle().fill(Palette.card).frame(width: 260, height: 260)
            HStack(spacing: 46) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(LinearGradient(colors: [.pink, .red], startPoint: .top, endPoint: .bottom))
                    .frame(width: 92, height: 92)
                    .background(RoundedRectangle(cornerRadius: 22).fill(.white).shadow(color: .black.opacity(0.06), radius: 10, y: 4))
                Image(systemName: "leaf.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.white)
                    .frame(width: 92, height: 92)
                    .background(RoundedRectangle(cornerRadius: 22).fill(Palette.ink))
            }
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(Palette.ink, .white)
                .scaleEffect(appear ? 1 : 0.3)
                .opacity(appear ? 1 : 0)
            chip("Steps").offset(x: -90, y: -110)
            chip("Sleep").offset(x: 95, y: 105)
            chip("Workouts").offset(x: -80, y: 110)
        }
        .onAppear { withAnimation(.spring(duration: 0.6).delay(0.3)) { appear = true } }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(.white).shadow(color: .black.opacity(0.06), radius: 6, y: 2))
    }
}

struct NotificationsStep: View {
    @Environment(AppState.self) private var state
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    var body: some View {
        OnboardingScaffold(title: "Let Vita nudge you",
                           subtitle: "A few short reminders a day — what to eat, when to move, when to sleep.",
                           progress: progress, buttonTitle: "Turn on reminders",
                           back: back,
                           next: { Task { await state.enableNotifications(); next() } },
                           secondary: ("Maybe later", next)) {
            VStack(spacing: 10) {
                notification("Lunch in 30 min", "Aim for ~650 kcal. Idea: chicken, rice and vegetables.", "now")
                notification("Time to wind down", "Bed at 23:15 gets you 8h. Put the phone away.", "22:30")
                    .scaleEffect(0.96).opacity(0.7)
            }
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 28).fill(LinearGradient(colors: [Palette.sleep.opacity(0.25), Palette.food.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
    }

    private func notification(_ title: String, _ body: String, _ time: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 16))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 9).fill(Palette.ink))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(time).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                Text(body).font(.system(size: 14)).foregroundStyle(Palette.ink.opacity(0.8))
            }
        }
        .padding(14)
        .vitaGlass(in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 14)
    }
}

// MARK: Plan

struct BuildingPlanStep: View {
    var done: () -> Void
    @State private var progress = 0.0

    private let checks = ["Calories & macros", "Daily steps", "Sleep window", "Meal reminders"]

    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            Text("\(Int(progress * 100))%")
                .font(.system(size: 64, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text("Building your plan").font(.system(size: 24, weight: .bold))
            ProgressView(value: progress).tint(Palette.ink).padding(.horizontal, 40)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(checks.enumerated()), id: \.offset) { i, c in
                    let isDone = progress >= Double(i + 1) / Double(checks.count)
                    HStack(spacing: 10) {
                        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isDone ? Palette.ink : Palette.stroke)
                        Text(c).foregroundStyle(isDone ? Palette.ink : Palette.secondary)
                    }
                    .font(.system(size: 17, weight: .medium))
                }
            }
            Spacer()
        }
        .padding(22)
        .task {
            for i in 1...50 {
                try? await Task.sleep(for: .milliseconds(40))
                withAnimation(.linear(duration: 0.04)) { progress = Double(i) / 50 }
            }
            try? await Task.sleep(for: .milliseconds(300))
            done()
        }
    }
}

struct PlanReadyStep: View {
    @Environment(AppState.self) private var state
    var start: () -> Void

    var body: some View {
        let plan = state.plan
        let bed = Coach.bedtime(for: state.profile, plan: plan)
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 36))
                .foregroundStyle(Palette.ink)
                .padding(.top, 40)
            Text("Your plan is ready")
                .font(.system(size: 34, weight: .bold))
                .padding(.top, 16)
            Text("Here's what a good day looks like for you.")
                .font(.system(size: 17)).foregroundStyle(Palette.secondary)
                .padding(.top, 8)

            VStack(spacing: 12) {
                row("fork.knife", Palette.food, "\(plan.calories.formatted()) kcal",
                    "\(plan.protein)g protein · \(plan.carbs)g carbs · \(plan.fat)g fat")
                row("figure.walk", Palette.steps, "\(plan.steps.formatted()) steps", "About \(plan.steps / 100) minutes of walking")
                row("figure.run", Palette.steps, "\(plan.weeklyActiveMinutes) min of workouts", "Per week, any sport counts")
                row("moon.fill", Palette.sleep, "\(Coach.formatHours(plan.sleepHours)) of sleep",
                    "Bed at \(bed.clockString), up at \(state.profile.wakeMinutes.clockString)")
            }
            .padding(.top, 32)

            Spacer()
            Text("Just tell Vita what you eat. It handles the rest.")
                .font(.system(size: 15)).foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)
            Button("Let's go", action: start)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.bottom, 8)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(Circle().fill(color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 20, weight: .bold, design: .rounded))
                Text(subtitle).font(.system(size: 14)).foregroundStyle(Palette.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Palette.card))
    }
}
