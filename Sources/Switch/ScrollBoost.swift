import AppKit

enum ScrollBoost {
    static func verticalScrollView(in root: NSView, at point: NSPoint) -> NSScrollView? {
        var found: NSScrollView?
        func visit(_ view: NSView) {
            if let scroll = view as? NSScrollView,
               let document = scroll.documentView,
               document.frame.height > scroll.contentView.bounds.height + 1,
               scroll.bounds.contains(scroll.convert(point, from: root)) {
                found = scroll
            }
            for subview in view.subviews { visit(subview) }
        }
        visit(root)
        return found
    }

    static func amplify(_ scroll: NSScrollView, from before: CGFloat, factor: CGFloat) {
        let clip = scroll.contentView
        let moved = clip.bounds.origin.y - before
        guard abs(moved) > 0.01, let document = scroll.documentView else { return }
        var origin = clip.bounds.origin
        origin.y = min(max(origin.y + moved * (factor - 1), 0), max(document.frame.height - clip.bounds.height, 0))
        clip.scroll(to: origin)
        scroll.reflectScrolledClipView(clip)
    }
}
