import CoreGraphics

enum CaptureResolution: String, CaseIterable, Identifiable {
    case low
    case standard
    case high
    case sharp

    var id: String { rawValue }

    var label: String {
        switch self {
        case .low: "Low"
        case .standard: "Standard"
        case .high: "High"
        case .sharp: "Sharp"
        }
    }

    var maxSide: CGFloat {
        switch self {
        case .low: 360
        case .standard: 640
        case .high: 1000
        case .sharp: 1600
        }
    }

    var detail: String {
        switch self {
        case .low: "Smallest and fastest. Best on older Macs or many windows."
        case .standard: "Crisp tiles at everyday sizes. The balanced default."
        case .high: "Sharper tiles on large pickers and external displays."
        case .sharp: "Full detail. Uses the most memory and capture time."
        }
    }
}
