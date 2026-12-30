import SwiftUI

// MARK: Buttons

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Palette.onInk)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(Capsule().fill(isEnabled ? Palette.ink : Palette.disabled))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

struct CircleIconButton: View {
    var systemName: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.card))
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: Cards

struct OptionCard: View {
    var symbol: String
    var title: String
    var subtitle: String? = nil
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Palette.card))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17, weight: .medium)).foregroundStyle(Palette.ink)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                }
                Spacer()
                ZStack {
                    Circle().stroke(selected ? Palette.ink : Palette.stroke, lineWidth: 1.5)
                    if selected {
                        Circle().fill(Palette.ink)
                        Circle().fill(Palette.onInk).frame(width: 8, height: 8)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, subtitle == nil ? 14 : 16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(selected ? Palette.ink : Palette.stroke, lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: selected) { _, isSelected in isSelected }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.stroke, lineWidth: 1))
    }
}

struct SegmentedToggle<T: Hashable>: View {
    var options: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, label in
                Button {
                    withAnimation(.snappy) { selection = value }
                } label: {
                    Text(label)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if selection == value {
                                Capsule().fill(Palette.segment)
                                    .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Palette.track))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: Glass

extension View {
    /// Liquid Glass on iOS 26+, material elsewhere.
    @ViewBuilder
    func vitaGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            self.background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: shape)
        }
        #else
        self.background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: shape)
        #endif
    }
}

// MARK: Ruler picker

struct RulerPicker: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double = 1

    @State private var position: Int?

    private var count: Int { Int(((range.upperBound - range.lowerBound) / step).rounded()) + 1 }
    private func index(for v: Double) -> Int {
        min(max(Int(((v - range.lowerBound) / step).rounded()), 0), count - 1)
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { i in
                        Rectangle()
                            .fill(Palette.secondary.opacity(i % 10 == 0 ? 0.9 : 0.5))
                            .frame(width: i % 10 == 0 ? 1.5 : 1, height: i % 10 == 0 ? 90 : (i % 5 == 0 ? 70 : 56))
                            .frame(width: 10, height: 100, alignment: .top)
                            .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, geo.size.width / 2 - 5, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $position, anchor: .center)
            .overlay(alignment: .top) {
                Capsule().fill(Palette.ink).frame(width: 3, height: 100).offset(y: -12)
            }
        }
        .frame(height: 100)
        .onAppear { position = index(for: value) }
        .onChange(of: position) { _, new in
            if let new { value = range.lowerBound + Double(new) * step }
        }
        .sensoryFeedback(.selection, trigger: position) { old, _ in old != nil }
    }
}

// MARK: Metric ring tile

struct MetricTile: View {
    var title: String
    var value: String
    var unit: String
    var progress: Double
    var color: Color
    var symbol: String

    var body: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.secondary)
                    Spacer()
                }
                ZStack {
                    RingView(progress: progress, color: color, lineWidth: 9)
                    Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(color)
                }
                .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 0) {
                    Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                        .contentTransition(.numericText())
                    Text(unit).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
            }
        }
    }
}

/// Keeps scrolled content from running under the status bar.
struct StatusBarShield: View {
    var color = Palette.background

    var body: some View {
        Color.clear.frame(height: 0)
            .background(color.opacity(0.96), ignoresSafeAreaEdges: .top)
    }
}
