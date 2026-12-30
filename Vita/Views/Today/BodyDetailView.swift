import SwiftUI

/// The day's heart rate and variability, last night's recovery, and that score over the last seven days.
struct BodyDetailView: View {
    var day: Date = .now
    @Environment(AppState.self) private var state

    var body: some View {
        DetailScreen(title: "Body", day: day) {
            if state.bandPaired {
                content
            } else {
                DetailCard {
                    Text("Connect your band to see heart rate, HRV and recovery.")
                    NavigationLink("Connect your band") { BandDeviceView() }
                        .font(.system(size: 16, weight: .semibold))
                        .frame(minHeight: 44)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        DetailCard {
            chartTitle("Heart rate")
            DayHeartChart(band: state.band, day: day, workouts: state.workouts(on: day), scrubs: true, floatingReadout: true)
                .frame(height: 200)
            chartTitle("Heart rate variability (HRV)")
                .padding(.top, 8)
            DayHeartChart(band: state.band, day: day, workouts: [], scrubs: true, floatingReadout: true, variability: true)
                .frame(height: 120)
            Text("Gray: your usual range at each time. Shaded: asleep.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
        }
        RecoveryCard(day: day)
    }

    private func chartTitle(_ text: String) -> some View {
        // The same look as the other cards' titles.
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}
