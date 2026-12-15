import Foundation

enum SleepQuality: String, Codable, CaseIterable {
    case poor, ok, great

    var title: String {
        switch self {
        case .poor: "Poor"
        case .ok: "OK"
        case .great: "Great"
        }
    }
}

/// Sleep entered by hand (in the app or from the Quick log widget). `day` is the morning you woke up ("yyyy-MM-dd").
struct SleepLog: Codable, Equatable {
    var day: String
    var hours: Double
    var quality: SleepQuality?
}
