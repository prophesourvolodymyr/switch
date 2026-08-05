import AppKit
import SwiftUI

struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> BackdropView {
        BackdropView(material: material, blendingMode: blendingMode)
    }

    func updateNSView(_ nsView: BackdropView, context: Context) {
        nsView.update(material: material, blendingMode: blendingMode)
    }
}

final class BackdropView: NSView {
    private let effectView: NSView

    init(material: NSVisualEffectView.Material, blendingMode: NSVisualEffectView.BlendingMode) {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.contentView = NSView()
            effectView = glass
        } else {
            let visual = NSVisualEffectView()
            visual.material = material
            visual.blendingMode = blendingMode
            visual.state = .active
            visual.isEmphasized = true
            effectView = visual
        }
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(effectView)
        update(material: material, blendingMode: blendingMode)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func update(material: NSVisualEffectView.Material, blendingMode: NSVisualEffectView.BlendingMode) {
        if let visual = effectView as? NSVisualEffectView {
            visual.material = material
            visual.blendingMode = blendingMode
            visual.state = .active
            visual.isEmphasized = true
        }
        if #available(macOS 26.0, *) {
            (effectView as? NSGlassEffectView)?.contentView?.frame = effectView.bounds
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        effectView.frame = bounds
        if #available(macOS 26.0, *) {
            (effectView as? NSGlassEffectView)?.contentView?.frame = effectView.bounds
        }
    }
}
