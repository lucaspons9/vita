import CoreBluetooth
import SwiftUI
import UIKit

/// The band's page: connect, sync, battery and forget. Push it in a navigation stack.
struct BandDeviceView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openURL) private var openURL
    @State private var confirmForget = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    header
                }
                if state.bandPaired {
                    paired
                } else {
                    unpaired
                }
            }
            .padding(20)
        }
        .background(Palette.homeBackground)
        .foregroundStyle(Palette.ink)
        .navigationTitle("Band")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .confirmationDialog("Forget this band?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget band", role: .destructive) { state.forgetBand() }
        } message: {
            Text("What was already read stays on this iPhone.")
        }
    }

    private var header: some View {
        let dot = BandDot(state.bandState, lastSync: state.bandLastSync)
        return VStack(spacing: 14) {
            BandGlyph(height: 76)
                .frame(width: 160, height: 160)
                .background(Circle().fill(Palette.homeCard))
                .overlay { if state.bandPaired, let battery = state.bandBattery { BatteryRing(battery: battery, lineWidth: 6) } }
            HStack(spacing: 8) {
                if let dot { Circle().fill(dot.color).frame(width: 9, height: 9) }
                Text(dot?.title ?? "No band connected")
                    .font(.system(size: 22, weight: .bold))
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.top, 12)
    }

    private var paired: some View {
        VStack(spacing: 20) {
            VStack(spacing: 0) {
                row("Battery", batteryText)
                Divider()
                row("Last synced", lastSync)
            }
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 20).fill(Palette.homeCard))
            if state.bandState == .failed { bluetoothHelp }
            Button(state.isSyncingBand ? "Syncing…" : "Sync now") { Task { await state.syncBand(force: true) } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(state.isSyncingBand)
            Button("Forget band", role: .destructive) { confirmForget = true }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.protein)
                .frame(minHeight: 44)
        }
    }

    private var unpaired: some View {
        VStack(spacing: 20) {
            Text("Heart rate, sleep and steps, read from your wrist.")
                .font(.system(size: 16))
                .foregroundStyle(Palette.secondary)
                .multilineTextAlignment(.center)
            Button("Connect your band") { Task { await state.pairBand() } }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    @ViewBuilder private var bluetoothHelp: some View {
        if CBManager.authorization == .denied {
            Button("Allow Bluetooth in Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .font(.system(size: 15, weight: .semibold))
            .frame(minHeight: 44)
        } else {
            Text("Keep the band close and charged, with Bluetooth on.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
        }
    }

    private var batteryText: String {
        guard let battery = state.bandBattery else { return "–" }
        return "\(battery.percent)%\(battery.charging == true ? " · Charging" : battery.isLow ? " · Low" : "")"
    }

    private var lastSync: String {
        guard let date = state.bandLastSync else { return "Never" }
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(date) ? time : "\(date.formatted(.dateTime.day().month(.abbreviated))), \(time)"
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.system(size: 16))
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}
