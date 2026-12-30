import Charts
import SwiftUI

/// Seven days as a line of dots with their values, shared by the detail pages so they read the same.
struct WeekTrend: View {
    /// The seven days shown, oldest first.
    var days: [Date]
    /// One per day that has a value.
    var points: [DayStat]

    var body: some View {
        let low = points.map(\.value).min() ?? 0, high = points.map(\.value).max() ?? 1
        let pad = max((high - low) * 0.3, 2)
        let first = days.first ?? .now, last = days.last ?? .now
        Chart(points) { point in
            LineMark(x: .value("Day", point.date), y: .value("Value", point.value))
                .foregroundStyle(Palette.ink)
            PointMark(x: .value("Day", point.date), y: .value("Value", point.value))
                .foregroundStyle(Palette.ink)
                .annotation(position: .top, spacing: 4) {
                    Text(Int(point.value.rounded()).formatted()).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                }
        }
        .chartXScale(domain: first...last, range: .plotDimension(padding: 18))
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: days) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), anchor: .top, collisionResolution: .disabled)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: 120)
    }
}
