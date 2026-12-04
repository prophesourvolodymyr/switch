import SwiftUI

/// Tosh brand tokens for SwitchinTosh. Type is the platform system font (SF Pro; SF Mono only for code).
enum SwitchTheme {
    enum Palette {
        static let positive = Color(red: 0.30, green: 0.85, blue: 0.45)
        static let destructive = Color(red: 1.0, green: 0.27, blue: 0.23)
        static let warning = Color(red: 1.0, green: 0.80, blue: 0.20)
        static let accent = Color(red: 0.04, green: 0.52, blue: 1.0)
    }

    enum Typography {
        static func display(_ size: CGFloat) -> Font {
            .system(size: size, weight: .heavy)
        }

        static func title(_ size: CGFloat = 15) -> Font {
            .system(size: size, weight: .bold)
        }

        static func label(_ size: CGFloat = 13) -> Font {
            .system(size: size, weight: .semibold)
        }

        static func body(_ size: CGFloat = 13) -> Font {
            .system(size: size, weight: .medium)
        }

        static func caption(_ size: CGFloat = 11) -> Font {
            .system(size: size, weight: .medium)
        }

        static func numeral(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
            .system(size: size, weight: weight, design: .rounded).monospacedDigit()
        }

        static func code(_ size: CGFloat = 11) -> Font {
            .system(size: size, weight: .medium, design: .monospaced)
        }
    }

    enum Motion {
        static let press = Animation.interpolatingSpring(mass: 1, stiffness: 420, damping: 22, initialVelocity: 0)
        static let fade = Animation.easeInOut(duration: 0.22)
        static let reducedFade = Animation.linear(duration: 0.12)
    }
}
