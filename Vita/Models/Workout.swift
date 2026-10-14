import Foundation

enum WorkoutKind: String, Codable, CaseIterable, Identifiable {
    case gym, run, walk, cycling, swim, teamSport, racket, yoga, hike, other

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
}
