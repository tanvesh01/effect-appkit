import SwiftUI

/// Unit-square vector geometry authored in TypeScript; no renderer host or JavaScript dependency.
public struct VectorDrawing: View {
    let props: VectorDrawingProps
    let phase: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric private var scaledSize: CGFloat

    public init(props: VectorDrawingProps) {
        self.init(props: props, percent: nil)
    }

    init(props: VectorDrawingProps, percent: CGFloat?) {
        self.props = props
        self.phase = percent.map { min(1, max(0, $0)) } ?? props.phase
        _scaledSize = ScaledMetric(wrappedValue: props.size, relativeTo: .title3)
    }

    private var timing: Animation? {
        guard let t = props.animation else { return nil }
        let a: Animation = t.curve == .linear ? .linear(duration: t.seconds) : .easeInOut(duration: t.seconds)
        return a.delay(t.delay ?? 0)
    }

    public var body: some View {
        let size = props.scaled == true ? scaledSize : props.size
        let paint = VectorPaint(layers: props.layers, phase: phase)
        Group {
            if reduceMotion { paint.transaction { $0.animation = nil } }
            else { paint.animation(timing, value: phase) }
        }
        .frame(width: size, height: size).allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct VectorPaint: View, Animatable {
    let layers: [VectorLayer]
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        Canvas { context, size in
            var ctx = context
            ctx.scaleBy(x: size.width, y: size.height)
            for layer in layers {
                let path = layer.path(at: phase)
                let opacity = layer.opacity?.at(phase) ?? 1
                let ink = GraphicsContext.Shading.color(layer.color.swiftColor.opacity(Double(opacity)))
                if let stroke = layer.stroke {
                    ctx.stroke(path, with: ink, style: .init(lineWidth: stroke, lineCap: .round, lineJoin: .round, dash: layer.dash ?? []))
                } else { ctx.fill(path, with: ink) }
            }
        }
    }
}

private extension VectorLayer {
    func path(at phase: CGFloat) -> Path {
        let center = CGPoint(x: 0.5, y: 0.5)
        func square(_ side: CGFloat) -> CGRect { CGRect(x: (1-side)/2, y: (1-side)/2, width: side, height: side) }
        switch shape {
        case .ellipse: return Path(ellipseIn: square(2 * (radius?.at(phase) ?? 0)))
        case .sector:
            let sweep = turns?.at(phase) ?? 0, r = radius?.at(phase) ?? 0
            if sweep == 0 { return Path() }
            if sweep == 1 { return Path(ellipseIn: square(2 * r)) }
            return Path { p in
                p.move(to: center)
                p.addArc(center: center, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(sweep)), clockwise: false)
                p.closeSubpath()
            }
        case .roundedRect:
            let side = width?.at(phase) ?? 0
            return RoundedRectangle(cornerRadius: (corner ?? 0) * side, style: .continuous).path(in: square(side))
        case .polyline:
            let path = Path { p in
                for (i, v) in (points ?? []).enumerated() {
                    let point = CGPoint(x: v.x, y: v.y)
                    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
            }
            let end = trim?.at(phase) ?? 1
            return end == 0 ? Path() : path.trimmedPath(from: 0, to: end)
        }
    }
}

private extension VectorLayer.Ink {
    var swiftColor: Color {
        switch self {
        case .primary: .primary
        case .secondary: .secondary
        case .blue: .blue
        case .white: .white
        case .accent: .accentColor
        }
    }
}
