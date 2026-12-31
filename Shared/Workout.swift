import Foundation

enum WorkoutKind: String, Codable, CaseIterable, Identifiable {
    case gym, run, walk, cycling, swim, teamSport, racket, yoga, hike, ski, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gym: "Gym"
        case .run: "Run"
        case .walk: "Walk"
        case .cycling: "Cycling"
        case .swim: "Swim"
        case .teamSport: "Team sport"
        case .racket: "Padel/Tennis"
        case .yoga: "Yoga/Pilates"
        case .hike: "Hike"
        case .ski: "Ski"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .run: "figure.run"
        case .walk: "figure.walk"
        case .cycling: "figure.outdoor.cycle"
        case .swim: "figure.pool.swim"
        case .teamSport: "figure.soccer"
        case .racket: "figure.tennis"
        case .yoga: "figure.yoga"
        case .hike: "figure.hiking"
        case .ski: "figure.skiing.downhill"
        case .other: "figure.mixed.cardio"
        }
    }

    /// Typical intensity (MET), for a rough calorie estimate of manual entries.
    var met: Double {
        switch self {
        case .gym: 5
        case .run: 9.8
        case .walk: 3.5
        case .cycling: 7.5
        case .swim: 7
        case .teamSport, .racket: 7
        case .yoga: 3
        case .hike: 6
        case .ski: 7
        case .other: 5
        }
    }
}

struct Workout: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var kind: WorkoutKind
    var minutes: Int
    var calories: Int
    /// Read from Apple Health (Watch, Fitness, Strava…) rather than logged in Vita.
    var fromHealth = false
    var distanceKm: Double? = nil
    /// Name of the default activity it was logged from, e.g. "Gym · 3–4 exercises".
    var note: String? = nil
    /// Set when logged from one of your usual activities.
    var presetID: UUID? = nil
    /// Added by Vita itself from a run it found; nil for everything else.
    var auto: Bool? = nil
}

/// A default activity the user does often ("Run 7 km", "Gym 30 min"), logged in one tap from the Quick log widget.
struct ActivityPreset: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var kind: WorkoutKind
    var minutes: Int
    var distanceKm: Double?
    /// Optional own name; otherwise built from kind and distance or minutes.
    var name: String = ""

    var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        if let km = distanceKm, km > 0 {
            return "\(kind.title) \(km.formatted(.number.precision(.fractionLength(0...1)))) km"
        }
        return "\(kind.title) \(minutes) min"
    }

    /// For the Quick log widget's row of five buttons: "Run 7 km", "Gym 30".
    var pillTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && trimmed.count <= 10 { return trimmed }
        if let km = distanceKm, km > 0 {
            return "\(kind.title) \(km.formatted(.number.precision(.fractionLength(0...1)))) km"
        }
        return "\(kind.title) \(minutes)"
    }

    /// Fits a small button: the own name if short, else "Run 7 km" or just "Gym".
    var shortTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && trimmed.count <= 12 { return trimmed }
        if let km = distanceKm, km > 0 {
            return "\(kind.title) \(km.formatted(.number.precision(.fractionLength(0...1)))) km"
        }
        return kind.title
    }

    /// The activities for the Quick log widget's two buttons: the ones picked in Edit Widget, and for a slot with
    /// no pick (or whose pick was deleted or repeated), the first of your activities not already showing.
    static func slots(from presets: [ActivityPreset], chosen: [UUID?]) -> [ActivityPreset] {
        var used = Set<UUID>()
        let picked = chosen.map { id -> ActivityPreset? in
            guard let preset = presets.first(where: { $0.id == id }), used.insert(preset.id).inserted else { return nil }
            return preset
        }
        var rest = presets.filter { !used.contains($0.id) }.makeIterator()
        return picked.compactMap { $0 ?? rest.next() }
    }

    /// Whether a distance makes sense for this kind of activity.
    static func hasDistance(_ kind: WorkoutKind) -> Bool {
        [.run, .walk, .cycling, .swim, .hike].contains(kind)
    }

    func workout(at end: Date = .now, weightKg: Double) -> Workout {
        Workout(date: end.addingTimeInterval(-Double(minutes * 60)), kind: kind, minutes: minutes,
                calories: Int((kind.met * weightKg * Double(minutes) / 60).rounded()),
                distanceKm: distanceKm, note: title, presetID: id)
    }
}
