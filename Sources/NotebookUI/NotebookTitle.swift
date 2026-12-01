import SwiftUI

public struct NotebookTitle: View {
    private let heading: NotebookProgressHeading<Text>
    private let font: Font

    public init(_ title: String, fraction: CGFloat, font: Font = .title.bold(), ringSize: CGFloat = 24,
                spacing: CGFloat = 9, animationDelay: Double = 0) {
        heading = NotebookProgressHeading(fraction: fraction, ringSize: ringSize, spacing: spacing, animationDelay: animationDelay) {
            Text(title)
        }
        self.font = font
    }

    public var body: some View {
        heading.font(font)
    }
}

/// The same animated dial and accessible progress value, with a caller-supplied heading.
public struct NotebookProgressHeading<Title: View>: View {
    private let fraction, ringSize, spacing: CGFloat
    private let animationDelay: Double
    private let title: Title
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(fraction: CGFloat, ringSize: CGFloat, spacing: CGFloat, animationDelay: Double,
                @ViewBuilder title: () -> Title) {
        self.fraction = min(1, max(0, fraction))
        self.ringSize = ringSize
        self.spacing = spacing
        self.animationDelay = animationDelay
        self.title = title()
    }

    public var body: some View {
        HStack(spacing: spacing) {
            // The final fraction of a turn expands the seal and draws its checkmark.
            CompletionDial(phase: fraction == 1 ? 1.09 : fraction, size: ringSize)
                .frame(width: ringSize, height: ringSize)
                .animation(reduceMotion ? nil : .easeInOut(duration: fraction == 1 ? 0.38 : 0.23)
                    .delay(animationDelay), value: fraction)
                .accessibilityHidden(true)
            title
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(Double(fraction), format: .percent))
        .accessibilityAddTraits(.isHeader)
    }
}

private struct CompletionDial: View, Animatable {
    var phase: CGFloat
    let size: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        let dots = max(0, 1 - phase * 30)
        let seal = min(1, max(0, (phase - 1) / 0.09))
        let rim = Circle().inset(by: size * 0.05)
        ZStack {
            rim.stroke(.blue.opacity(Double(dots)),
                       style: StrokeStyle(lineWidth: size * 0.095, lineCap: .round, dash: [0.01, size * 0.18]))
            rim.stroke(.blue.opacity(Double(1 - dots)), lineWidth: size * 0.095)
            if phase > 0 {
                Path { sector in
                    let center = CGPoint(x: size / 2, y: size / 2)
                    sector.move(to: center)
                    sector.addArc(center: center, radius: size * (0.30 + 0.20 * seal), startAngle: .degrees(-90),
                                  endAngle: .degrees(-90 + 360 * Double(min(phase, 1))), clockwise: false)
                    sector.closeSubpath()
                }
                .fill(.blue)
            }
            if seal > 0 {
                NotebookCheckmark().trim(from: 0, to: seal)
                    .stroke(.white, style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
