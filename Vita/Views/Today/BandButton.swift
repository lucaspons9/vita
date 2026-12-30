import SwiftUI

/// Where the band stands, as the dot shows it.
enum BandDot: Equatable {
    case looking, fresh, failed

    /// Nil without a band.
    init?(_ state: BandState, lastSync: Date?, now: Date = .now) {
        switch state {
        case .notPaired: return nil
        case .syncing: self = .looking
        case .failed: self = .failed
        case .synced:
            // Green only while the data is under 15 minutes old.
            let fresh = lastSync.map { now.timeIntervalSince($0) < BandState.freshFor } ?? false
            self = fresh ? .fresh : .looking
        }
    }

    var color: Color {
        switch self {
        case .looking: Palette.looking
        case .fresh: Palette.steps
        case .failed: Palette.protein
        }
    }

    var title: String {
        switch self {
        case .looking: "Syncing"
        case .fresh: "Up to date"
        case .failed: "Can't connect"
        }
    }
}

/// A bracelet: a thin loop seen from a little above, with the sensor at the front.
struct BandGlyph: View {
    var height: CGFloat = 18

    var body: some View {
        let line = max(height * 0.09, 1.4)
        ZStack {
            Ellipse()
                .strokeBorder(lineWidth: line)
                .frame(width: height * 1.2 - line, height: height * 0.6 + line)
                .offset(y: -height * 0.06)
            RoundedRectangle(cornerRadius: height * 0.11)
                .frame(width: height * 0.5, height: height * 0.3)
                .offset(y: height * 0.25)
        }
        .frame(width: height * 1.2, height: height)
        .accessibilityHidden(true)
    }
}

/// The battery as a ring around the band.
struct BatteryRing: View {
    var battery: BandBattery
    var lineWidth: CGFloat = 2.5

    var body: some View {
        let color = battery.charging == true ? Palette.steps : battery.isLow ? Palette.protein : Palette.ink
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(Double(battery.percent) / 100, 0.02), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Top of Home: opens the band's page. The dot is the connection; the ring shows only when the battery is low or
/// charging.
struct BandButton: View {
    @Environment(AppState.self) private var state

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let dot = BandDot(state.bandState, lastSync: state.bandLastSync)
            let battery = state.bandBattery.flatMap { $0.isLow || $0.charging == true ? $0 : nil }
            NavigationLink {
                BandDeviceView()
            } label: {
                VStack(spacing: 2) {
                    BandGlyph(height: 17)
                    if let dot { Circle().fill(dot.color).frame(width: 6, height: 6) }
                }
                .frame(width: 38, height: 38)
                .background(Circle().fill(Palette.homeCard))
                .overlay { if let battery, dot != nil { BatteryRing(battery: battery) } }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(dot == nil ? "Connect your band" : "Band")
            .accessibilityValue(spoken(dot, battery))
            .accessibilityIdentifier("band")
        }
        .fixedSize()
    }

    private func spoken(_ dot: BandDot?, _ battery: BandBattery?) -> String {
        guard let dot else { return "" }
        guard let battery else { return dot.title }
        return "\(dot.title), battery \(battery.percent) percent\(battery.charging == true ? ", charging" : ", low")"
    }
}
