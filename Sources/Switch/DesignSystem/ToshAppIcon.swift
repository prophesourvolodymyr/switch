import SwiftUI

enum ToshIconFamily: CaseIterable {
    case blue
    case violet
    case teal
    case amber
    case rose
    case graphite
    case green
    case red
    case indigo
    case orange

    var color: Color {
        switch self {
        case .blue: Color(red: 0.04, green: 0.52, blue: 1.0)
        case .violet: Color(red: 0.62, green: 0.36, blue: 0.98)
        case .teal: Color(red: 0.20, green: 0.78, blue: 0.86)
        case .amber: Color(red: 1.0, green: 0.62, blue: 0.04)
        case .rose: Color(red: 1.0, green: 0.35, blue: 0.62)
        case .graphite: Color(white: 0.58)
        case .green: Color(red: 0.20, green: 0.80, blue: 0.40)
        case .red: Color(red: 1.0, green: 0.27, blue: 0.23)
        case .indigo: Color(red: 0.38, green: 0.36, blue: 0.95)
        case .orange: Color(red: 1.0, green: 0.45, blue: 0.10)
        }
    }
}

struct ToshAppIcon: View {
    let symbol: String
    var family: ToshIconFamily = .blue
    var size: CGFloat = 34

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
        let tint = family.color
        ZStack {
            shape.fill(Color.black)
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: tint, location: 0),
                        .init(color: tint.opacity(0.6), location: 0.3),
                        .init(color: tint.opacity(0.14), location: 0.62),
                        .init(color: .clear, location: 0.92),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            shape.fill(
                RadialGradient(
                    colors: [tint.opacity(0.5), .clear],
                    center: UnitPoint(x: 0.5, y: 0.04),
                    startRadius: 0,
                    endRadius: size * 0.8
                )
            )
            shape
                .strokeBorder(tint.opacity(0.75), lineWidth: max(size * 0.04, 0.8))
                .blur(radius: size * 0.025)
                .clipShape(shape)
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(Color.white)
                .shadow(color: Color.white.opacity(0.5), radius: size * 0.07)
            shape.strokeBorder(Color.white.opacity(0.14), lineWidth: max(size * 0.012, 0.5))
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.4), radius: size * 0.1, y: size * 0.06)
        .accessibilityHidden(true)
    }
}
