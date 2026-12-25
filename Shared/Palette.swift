import SwiftUI
import UIKit
import WidgetKit

/// Vita's colours. Each one has a light and a dark value and follows the colour scheme it's drawn in
/// (the system's, or the one picked in You → Appearance), in the app and in the widgets.
enum Palette {
    // Neutrals
    /// Screen background.
    static let background = dynamic(light: .white, dark: .black)
    /// Home's background, a step behind its white (or dark grey) cards. Also the fill of buttons inside them.
    static let canvas = dynamic(light: rgb(0.949, 0.949, 0.961), dark: gray(0.045))
    /// Cards, tiles and widgets.
    static let surface = dynamic(light: .white, dark: gray(0.11))
    /// The dictate button: white in light mode, near-black in dark.
    static let button = dynamic(light: .white, dark: gray(0.07))
    static let inkUI = dynamicUI(light: rgb(0.11, 0.11, 0.14), dark: gray(0.96))
    static let ink = Color(inkUI)
    /// Text and icons drawn on an `ink` fill.
    static let onInkUI = dynamicUI(light: .white, dark: gray(0.07))
    static let onInk = Color(onInkUI)
    static let secondary = dynamic(light: rgb(0.54, 0.54, 0.58), dark: rgb(0.60, 0.60, 0.64))
    /// Soft fill for chips and icon circles.
    static let card = dynamic(light: rgb(0.97, 0.97, 0.99), dark: gray(0.17))
    static let stroke = dynamic(light: rgb(0.90, 0.90, 0.93), dark: gray(0.20))
    static let track = dynamic(light: rgb(0.92, 0.92, 0.94), dark: gray(0.22))
    /// Selected segment of a segmented control.
    static let segment = dynamic(light: .white, dark: gray(0.36))
    static let disabled = dynamic(light: gray(0.72), dark: gray(0.32))

    // Accents (a touch lighter in dark mode, so they keep their contrast on black)
    static let food = dynamic(light: rgb(1.00, 0.55, 0.26), dark: rgb(1.00, 0.60, 0.32))
    static let steps = dynamic(light: rgb(0.20, 0.78, 0.45), dark: rgb(0.25, 0.82, 0.50))
    static let sleep = dynamic(light: rgb(0.42, 0.40, 0.95), dark: rgb(0.53, 0.51, 1.00))
    static let protein = dynamic(light: rgb(0.93, 0.38, 0.42), dark: rgb(0.96, 0.45, 0.49))
    static let carbs = dynamic(light: rgb(0.95, 0.68, 0.25), dark: rgb(0.97, 0.72, 0.32))
    static let fat = dynamic(light: rgb(0.35, 0.56, 0.95), dark: rgb(0.45, 0.64, 1.00))

    // Band
    /// Home's top card and the day it belongs to: dark in both modes, so its text is always white.
    static let hero = dynamic(light: rgb(0.11, 0.11, 0.14), dark: rgb(0.16, 0.16, 0.185))
    /// Drawn on `hero`.
    static let heart = Color(red: 1.00, green: 0.42, blue: 0.47)
    static let night = Color(red: 0.53, green: 0.51, blue: 1.00).opacity(0.28)
    static let sleepAwake = dynamic(light: rgb(0.73, 0.73, 0.77), dark: rgb(0.47, 0.47, 0.50))
    static let sleepREM = dynamic(light: rgb(0.42, 0.40, 0.95), dark: rgb(0.73, 0.71, 1.00))
    static let sleepLight = dynamic(light: rgb(0.56, 0.55, 0.96), dark: rgb(0.56, 0.54, 1.00))
    static let sleepDeep = dynamic(light: rgb(0.25, 0.22, 0.72), dark: rgb(0.42, 0.38, 0.94))

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r, green: g, blue: b, alpha: 1)
    }

    private static func gray(_ w: CGFloat) -> UIColor { UIColor(white: w, alpha: 1) }

    private static func dynamicUI(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(dynamicUI(light: light, dark: dark))
    }
}

/// Light, dark, or whatever the iPhone is set to (the default). Stored in the App Group so the widgets follow it too.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var uiStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// `-appearance dark` (or `light`) at launch overrides the saved choice without changing it (screenshots).
    static var launchOverride: Appearance? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-appearance"), i + 1 < args.count else { return nil }
        return Appearance(rawValue: args[i + 1])
    }

    static var saved: Appearance {
        AppGroup.defaults.string(forKey: key).flatMap(Appearance.init) ?? .system
    }
}

extension View {
    /// Widget background and colour scheme, following You → Appearance.
    /// `wash` puts the sleep → food colour wash behind the widget instead of the flat surface.
    func vitaWidgetStyle(wash: Bool = false) -> some View {
        modifier(WidgetAppearance(appearance: Appearance.saved, wash: wash))
    }
}

extension View {
    /// The small Quick log: always dark graphite with light text, whatever the appearance.
    func vitaNightWidgetStyle() -> some View {
        environment(\.colorScheme, .dark)
            .containerBackground(for: .widget) { NightBackground() }
    }
}

/// Cool graphite, a touch lighter at the top.
struct NightBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.114, green: 0.129, blue: 0.157), Color(red: 0.051, green: 0.059, blue: 0.075)],
                       startPoint: .top, endPoint: .bottom)
    }
}

private struct WidgetAppearance: ViewModifier {
    var appearance: Appearance
    var wash: Bool
    @Environment(\.colorScheme) private var system

    func body(content: Content) -> some View {
        let scheme = appearance.colorScheme ?? system
        content
            .environment(\.colorScheme, scheme)
            .containerBackground(for: .widget) {
                Group {
                    if wash { WidgetWash() } else { Palette.surface }
                }
                .environment(\.colorScheme, scheme)
            }
    }
}

/// Quick log's background: the surface with an indigo (sleep) glow from the top-left and a warm (food) glow from the bottom-right.
struct WidgetWash: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            Palette.surface
            RadialGradient(colors: [Palette.sleep.opacity(dark ? 0.30 : 0.20), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 220)
            RadialGradient(colors: [Palette.food.opacity(dark ? 0.24 : 0.20), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 220)
        }
    }
}

struct RingView: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
