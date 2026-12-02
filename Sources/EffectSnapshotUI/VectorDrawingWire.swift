import Foundation

enum VectorScalar: Decodable {
    struct Track: Decodable { let start, end, from, to: CGFloat; let easeOut: Bool? }
    case constant(CGFloat), track(Track)

    init(from decoder: Decoder) throws {
        let data = try decoder.singleValueContainer()
        if let constant = try? data.decode(CGFloat.self) { self = .constant(constant) }
        else { self = .track(try data.decode(Track.self)) }
    }

    func fits(_ max: CGFloat) -> Bool {
        switch self {
        case .constant(let n): return (0...max).contains(n)
        case .track(let t): return t.start >= 0 && t.end <= 2 && t.start < t.end &&
            (0...max).contains(t.from) && (0...max).contains(t.to)
        }
    }

    func at(_ phase: CGFloat) -> CGFloat {
        switch self {
        case .constant(let n): return n
        case .track(let t):
            let u = min(1, max(0, (phase - t.start) / (t.end - t.start)))
            return t.from + (t.to - t.from) * (t.easeOut == true ? 1 - (1 - u) * (1 - u) : u)
        }
    }
}

struct VectorLayer: Decodable {
    enum Shape: String, Decodable { case ellipse, sector, roundedRect, polyline }
    enum Ink: String, Decodable { case primary, secondary, blue, white, accent }
    struct Point: Decodable { let x, y: CGFloat }
    let shape: Shape, color: Ink
    let radius, width, turns, trim, opacity: VectorScalar?
    let corner, stroke: CGFloat?
    let dash: [CGFloat]?
    let points: [Point]?

    var isValid: Bool {
        guard opacity?.fits(1) != false, stroke.map({ (0.001...1).contains($0) }) != false,
              dash.map({ (1...8).contains($0.count) && $0.allSatisfy { (0.0001...1).contains($0) } }) != false else { return false }
        switch shape {
        case .ellipse: return radius?.fits(0.5) == true
        case .sector: return radius?.fits(0.5) == true && turns?.fits(1) == true
        case .roundedRect: return width?.fits(1) == true && corner.map { (0...0.5).contains($0) } == true
        case .polyline: return trim?.fits(1) != false && points.map { p in
            (2...64).contains(p.count) && p.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }
        } == true
        }
    }
}

/// Validate on the native side too: custom view props can arrive without going through the TypeScript builder.
public struct VectorDrawingProps: Decodable {
    struct Timing: Decodable {
        enum Curve: String, Decodable { case linear, easeInOut }
        let curve: Curve, seconds: Double, delay: Double?
    }
    let size, phase: CGFloat
    let scaled: Bool?
    let animation: Timing?
    let layers: [VectorLayer]

    enum Keys: CodingKey { case size, phase, scaled, animation, layers }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        size = try c.decode(CGFloat.self, forKey: .size)
        phase = try c.decode(CGFloat.self, forKey: .phase)
        scaled = try c.decodeIfPresent(Bool.self, forKey: .scaled)
        animation = try c.decodeIfPresent(Timing.self, forKey: .animation)
        var items = try c.nestedUnkeyedContainer(forKey: .layers)
        guard (1...256).contains(size), (0...2).contains(phase), (items.count ?? 0) <= 32,
              (0...2).contains(animation?.seconds ?? 0), (0...2).contains(animation?.delay ?? 0) else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "Drawing exceeds limits"))
        }
        var decoded: [VectorLayer] = []
        while !items.isAtEnd {
            let layer = try items.decode(VectorLayer.self)
            guard layer.isValid, decoded.count < 32 else {
                throw DecodingError.dataCorruptedError(in: items, debugDescription: "Invalid drawing layer")
            }
            decoded.append(layer)
        }
        layers = decoded
    }
}
