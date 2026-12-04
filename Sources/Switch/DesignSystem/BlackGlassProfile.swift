import SwiftUI

extension SwitchTheme {
    enum BlackGlass {
        static let windowHold: CGFloat = 0.0
        static let windowFeatherEnd: CGFloat = 0.9
        static let windowReadability: CGFloat = 0.12
        static let windowStrength: Double = 0.78
        static let graphite = Color(white: 0.085)
        static let tint = Color.black.opacity(0.16)
        static let lift: Double = 0.10
        static let rimStops: [CGFloat] = [0, 0.25, 0.7, 1]
        static let rimAlphas: [Double] = [0.42, 0.12, 0.05, 0.22]
        static let rimStrength: Double = 0.9
    }
}

/// A named dark-glass recipe: how much black settles at the bottom and how far up it fades.
struct GlassLook: Equatable {
    var hold: CGFloat
    var featherEnd: CGFloat
    var strength: Double
    var tint: Double
}

extension BlackGlassSurface {
    init(shape: S, look: GlassLook, readability: CGFloat = SwitchTheme.BlackGlass.windowReadability, forceOpaque: Bool = false, frostedRadius: CGFloat? = nil) {
        self.init(
            shape: shape,
            hold: look.hold,
            featherEnd: look.featherEnd,
            tint: Color.black.opacity(look.tint),
            readability: readability,
            forceOpaque: forceOpaque,
            strength: look.strength,
            frostedRadius: frostedRadius
        )
    }
}

enum GlassProfile {
    static func alpha(at heightFraction: Double, hold: Double, featherEnd: Double) -> Double {
        let t = min(max(heightFraction, 0), 1)
        let start = min(max(hold, 0), 1)
        if t <= start { return 1 }
        guard featherEnd > start else { return 0 }
        if t >= featherEnd { return 0 }
        return 1 - smoothstep((t - start) / (featherEnd - start))
    }

    static func stops(
        hold: Double,
        featherEnd: Double,
        featherSamples: Int = 10
    ) -> [(location: Double, alpha: Double)] {
        let start = min(max(hold, 0), 1)
        let end = min(max(featherEnd, start), 1)
        let samples = max(featherSamples, 2)
        var locations: [Double] = [0, 1]
        for index in 0...samples {
            locations.append(start + (end - start) * Double(index) / Double(samples))
        }
        let unique = Set(locations.map { ($0 * 10_000).rounded() / 10_000 }).sorted()
        return unique.map { (location: $0, alpha: alpha(at: $0, hold: start, featherEnd: end)) }
    }

    static func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

struct BlackGlassProfile {
    var hold: CGFloat
    var featherEnd: CGFloat
    var readability: CGFloat
    var lift: Double

    private static let bandSamples = 24
    private static let bandSpan = 0.06

    private var start: Double {
        min(max(Double(hold), 0), 1)
    }

    private var end: Double {
        min(max(Double(featherEnd), start), 1)
    }

    var hasBand: Bool {
        readability > 0.001
    }

    var hasLift: Bool {
        lift > 0.001 && start < 0.995
    }

    func coverage(at t: Double) -> Double {
        GlassProfile.alpha(at: t, hold: start, featherEnd: end)
    }

    func band(at t: Double) -> Double {
        let edge = max(end - Self.bandSpan, 0)
        let u = min(max((t - edge) / Self.bandSpan, 0), 1)
        return Double(readability) * (1 - u * u * (3 - 2 * u))
    }

    func bodyStops() -> [Gradient.Stop] {
        GlassProfile.stops(hold: start, featherEnd: end).map {
            Gradient.Stop(color: Color.black.opacity($0.alpha), location: CGFloat($0.location))
        }
    }

    func bandStops() -> [Gradient.Stop] {
        var positions = (0..<Self.bandSamples).map { Double($0) / Double(Self.bandSamples - 1) }
        positions.append(max(end - Self.bandSpan, 0))
        positions.append(end)
        let unique = Set(positions.map { ($0 * 10_000).rounded() / 10_000 }.filter { $0 >= 0 && $0 <= 1 })
        return unique.sorted().map {
            Gradient.Stop(color: Color.black.opacity(band(at: $0)), location: CGFloat($0))
        }
    }

    func liftStops() -> [Gradient.Stop] {
        let span = 1 - start
        return [
            Gradient.Stop(color: Color.white.opacity(0), location: 0),
            Gradient.Stop(color: Color.white.opacity(0), location: CGFloat(start)),
            Gradient.Stop(color: Color.white.opacity(lift * 0.12), location: CGFloat(start + span * 0.35)),
            Gradient.Stop(color: Color.white.opacity(lift * 0.45), location: CGFloat(start + span * 0.7)),
            Gradient.Stop(color: Color.white.opacity(lift), location: 1),
        ]
    }
}
