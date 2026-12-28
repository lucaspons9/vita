import SwiftUI

/// "Updating…" while the band is being read, otherwise when it last was.
struct BandStatus: View {
    var lastSync: Date?
    var isSyncing: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isSyncing {
                ProgressView().controlSize(.mini).tint(.gray)
                Text("Updating from your band…")
            } else if let lastSync {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11, weight: .semibold))
                Text("Last updated \(when(lastSync))").contentTransition(.numericText())
            }
        }
        .font(.system(size: 13))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func when(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(date)
            ? "at \(time)" : "\(date.formatted(.dateTime.day().month(.abbreviated))), \(time)"
    }
}

/// A small capsule that drops in after a sync and leaves by itself.
struct UpdatedToast: View {
    var trigger: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if shown {
                Label("Updated", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .symbolEffect(.bounce, value: trigger)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                    .padding(.top, 8)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
        .sensoryFeedback(.success, trigger: trigger)
        .task(id: trigger) {
            guard trigger > 0 else { return }
            withAnimation(.bouncy) { shown = true }
            AccessibilityNotification.Announcement("Updated").post()
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.smooth) { shown = false }
        }
    }
}
