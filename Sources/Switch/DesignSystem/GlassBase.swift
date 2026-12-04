import Foundation

enum GlassBase: String, CaseIterable, Identifiable {
    case liquid
    case frosted
    case solid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .liquid: "Liquid"
        case .frosted: "Frosted"
        case .solid: "Solid"
        }
    }

    var detail: String {
        switch self {
        case .liquid: "The Tosh base: clear liquid glass with black settling at the bottom, the same as the Settings window."
        case .frosted: "A plain frosted blur with the same black fade. Use it if the liquid glass ever looks flat."
        case .solid: "A solid dark base with no transparency."
        }
    }
}
