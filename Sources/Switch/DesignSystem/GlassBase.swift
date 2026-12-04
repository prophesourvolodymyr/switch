import Foundation

enum GlassBase: String, CaseIterable, Identifiable {
    case clear
    case frosted
    case solid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .clear: "Clear"
        case .frosted: "Frosted"
        case .solid: "Solid"
        }
    }

    var detail: String {
        switch self {
        case .clear: "Clear liquid glass: see-through and glossy, with black settling at the bottom. The ClippyTosh base."
        case .frosted: "Frosted liquid glass: the same base, blurred more behind it."
        case .solid: "A solid dark base with no transparency."
        }
    }
}
