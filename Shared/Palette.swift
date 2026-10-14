import SwiftUI

enum Palette {
    static let ink = Color(red: 0.11, green: 0.11, blue: 0.14)
    static let secondary = Color(red: 0.54, green: 0.54, blue: 0.58)
    static let card = Color(red: 0.97, green: 0.97, blue: 0.99)
    static let stroke = Color(red: 0.90, green: 0.90, blue: 0.93)
    static let track = Color(red: 0.92, green: 0.92, blue: 0.94)
    static let food = Color(red: 1.00, green: 0.55, blue: 0.26)
    static let steps = Color(red: 0.20, green: 0.78, blue: 0.45)
    static let sleep = Color(red: 0.42, green: 0.40, blue: 0.95)
    static let protein = Color(red: 0.93, green: 0.38, blue: 0.42)
    static let carbs = Color(red: 0.95, green: 0.68, blue: 0.25)
    static let fat = Color(red: 0.35, green: 0.56, blue: 0.95)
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
