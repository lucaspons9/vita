import Foundation

/// What the coach is told about you: a compact summary of daily figures, never raw signals, and no name or
/// identifiers. Only built when a question is sent, after consent (see `AIConsent.swift` and docs/privacy.html:
/// keep them in step with what goes in here).
@MainActor
enum CoachSummary {
    static func text(for state: AppState, now: Date = .now) -> String {
        let cal = Calendar.current
        let profile = state.profile, plan = state.plan
        let days = StatsData.days(state)
        let today = cal.startOfDay(for: now)
        let format = FoodAnalyzer.dayFormatter
        func number(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) }

        var out: [String] = []
        out.append("Now: \(format.string(from: now)) \(String(format: "%02d:%02d", now.minutesSinceMidnight / 60, now.minutesSinceMidnight % 60)). Today's numbers are still partial.")
        out.append("Person: \(profile.age) years, \(profile.sex.rawValue), \(number(profile.heightCm)) cm, \(number(profile.weightKg)) kg, goal: \(profile.goal.title.lowercased()), \(profile.activity.dailyTitle.lowercased()).")
        out.append("Daily goals: \(plan.calories) kcal, \(plan.protein) g protein, \(plan.stepGoal) steps, \(number(plan.sleepHours)) h sleep. Weekly: \(plan.weeklyActiveMinutes) workout min.")
        if !profile.avoidFoods.isEmpty { out.append("Doesn't eat: \(profile.avoidFoods.joined(separator: ", ").prefix(300))") }
        out.append(state.bandPaired ? "Wears the band." : "No band: no heart rate, HRV, stress, sleep stages or Recovery.")

        // HRV and stress are only worked out for the last week.
        let nights = Dictionary(NightSummary.week(band: state.band, to: today).map { (cal.startOfDay(for: $0.day), $0) },
                                uniquingKeysWith: { $1 })
        out.append("\nLast 14 days (missing = not recorded; kcal burned are estimates):")
        for day in days.suffix(14) {
            var parts: [String] = []
            if day.sleepHours > 0 { parts.append("sleep \(number(day.sleepHours))h") }
            if let s = day.sleepScore { parts.append("sleep score \(s)") }
            if let r = day.recovery { parts.append("recovery \(r)") }
            if let bpm = day.restingHeartRate { parts.append("resting \(Int(bpm.rounded())) bpm") }
            if let night = nights[cal.startOfDay(for: day.date)] {
                if let hrv = night.hrv { parts.append("HRV \(Int(hrv.rounded())) ms") }
                if let stress = night.stress { parts.append("stress \(Int(stress.rounded()))") }
            }
            if day.steps > 0 { parts.append("\(day.steps) steps") }
            else if day.walkMeters > 0 { parts.append("walked \(number(Double(day.walkMeters) / 1000)) km") }
            if let burned = day.activeCalories { parts.append("burned \(burned) kcal") }
            if day.workoutMinutes > 0 { parts.append("workout \(day.workoutMinutes) min") }
            if day.mealCount > 0 { parts.append("ate \(day.calories) kcal, \(day.protein) g protein, \(day.mealCount) meals") }
            if !parts.isEmpty { out.append("\(format.string(from: day.date)): \(parts.joined(separator: ", "))") }
        }

        let meals = state.todayMeals
        if !meals.isEmpty {
            out.append("\nToday's meals:")
            for meal in meals.suffix(8) {
                out.append("\(meal.type.rawValue): \(meal.title.prefix(60)) (\(meal.calories) kcal, \(meal.protein) g protein)")
            }
        }

        if let since = cal.date(byAdding: .day, value: -13, to: today) {
            let workouts = state.workouts.filter { $0.date >= since }
            if !workouts.isEmpty {
                out.append("\nWorkouts, last 14 days: " + workouts.suffix(20)
                    .map { "\(format.string(from: $0.date)) \($0.kind.title) \($0.minutes) min" }.joined(separator: "; "))
            }
        }

        let top = Insights.topFoods(state.meals, days: 30, limit: 8, today: now)
        if !top.isEmpty {
            out.append("Eaten most, last 30 days: " + top.map { "\($0.name.prefix(40)) x\($0.count)" }.joined(separator: ", "))
        }

        // Older history as weekly averages.
        let older = days.filter { $0.date > (cal.date(byAdding: .day, value: -91, to: today) ?? today) && $0.date < today }
        var weeks: [Date: [String]] = [:]
        func add(_ label: String, _ value: (DaySummary) -> Double?) {
            for week in StatsData.weekly(older, value: value) {
                weeks[week.week, default: []].append("\(label) \(number(week.value))")
            }
        }
        add("sleep h") { $0.sleepHours > 0 ? $0.sleepHours : nil }
        add("steps") { $0.steps > 0 ? Double($0.steps) : nil }
        add("resting bpm") { $0.restingHeartRate }
        add("kcal") { $0.mealCount >= 2 ? Double($0.calories) : nil }
        add("workout min a day") { Double($0.workoutMinutes) }
        if weeks.count > 2 {
            out.append("\nWeekly averages (week starting):")
            for (week, parts) in weeks.sorted(by: { $0.key < $1.key }) {
                out.append("\(format.string(from: week)): \(parts.joined(separator: ", "))")
            }
        }

        return String(out.joined(separator: "\n").prefix(CoachService.maxContextChars))
    }
}
