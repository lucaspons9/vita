import Foundation

/// The period picked at the top of Stats.
enum StatsPeriod: Hashable, CaseIterable {
    case week, month, quarter

    var title: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .quarter: "3 months"
        }
    }

    var days: Int {
        switch self {
        case .week: 7
        case .month: 30
        case .quarter: 90
        }
    }

    /// Days averaged into one point of a trend line.
    var bucket: Int {
        switch self {
        case .week: 1
        case .month: 3
        case .quarter: 7
        }
    }
}

/// A trend line with the period's average and how it moved.
struct StatsTrend {
    /// x from 0 (oldest) to 1 (newest); y in the value's own unit.
    var points: [CGPoint] = []
    var average: Double?
    /// Against the period before; with no data there, the newer half of this one against the older half.
    var change: Double?
}

enum StatsData {
    /// The app's day summaries without the nights it only assumed (your usual night when nothing was recorded):
    /// Stats and the coach only read what was measured or entered.
    @MainActor
    static func days(_ state: AppState) -> [DaySummary] {
        state.daySummaries().map { day in
            guard day.sleepHours > 0, state.sleepSource(for: day.date) == .assumed else { return day }
            var day = day
            day.sleepHours = 0
            return day
        }
    }

    /// `includeToday`: false for totals that are still adding up (steps, food).
    static func trend(_ days: [DaySummary], period: StatsPeriod, includeToday: Bool, today: Date = .now,
                      value: (DaySummary) -> Double?) -> StatsTrend {
        let cal = Calendar.current
        let start = cal.startOfDay(for: today)
        var byOffset: [Int: Double] = [:]
        for day in days {
            let offset = cal.dateComponents([.day], from: cal.startOfDay(for: day.date), to: start).day ?? -1
            if offset >= 0, let v = value(day) { byOffset[offset] = v }
        }

        let first = includeToday ? 0 : 1
        let length = period.days
        func mean(_ from: Int, _ to: Int) -> Double? {
            let values = (from..<to).compactMap { byOffset[$0] }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }

        var out = StatsTrend()
        out.average = mean(first, first + length)
        let buckets = (length + period.bucket - 1) / period.bucket
        // Oldest first.
        for i in (0..<buckets).reversed() {
            let from = first + i * period.bucket
            guard let v = mean(from, min(from + period.bucket, first + length)) else { continue }
            out.points.append(CGPoint(x: Double(buckets - 1 - i) / Double(max(buckets - 1, 1)), y: v))
        }
        if let now = out.average, let before = mean(first + length, first + 2 * length) {
            out.change = now - before
        } else if let newer = mean(first, first + length / 2), let older = mean(first + length / 2, first + length) {
            out.change = newer - older
        }
        return out
    }

    /// Weekly averages over everything recorded, oldest first, for the slow trends.
    static func weekly(_ days: [DaySummary], value: (DaySummary) -> Double?) -> [(week: Date, value: Double)] {
        let cal = Calendar.vita
        var byWeek: [Date: [Double]] = [:]
        for day in days {
            guard let v = value(day), let week = cal.dateInterval(of: .weekOfYear, for: day.date)?.start else { continue }
            byWeek[week, default: []].append(v)
        }
        return byWeek.sorted { $0.key < $1.key }.map { (week: $0.key, value: $0.value.reduce(0, +) / Double($0.value.count)) }
    }
}
