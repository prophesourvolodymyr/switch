import AppKit

extension SwitchModel {
    var usesBento: Bool {
        let prefs = SwitchPreferences.shared
        return prefs.layoutStyle == .bento && prefs.capturesWindows && !prefs.listLayout && mode != .spaces
    }

    var bentoColumns: Int {
        PickerLayout.gridColumns(configured: SwitchPreferences.shared.gridColumns, count: windows.count)
    }

    var bentoContentWidth: CGFloat {
        max(mainSize.width - PickerLayout.gridHorizontalPadding * 2, 1)
    }

    func bentoLayout(for list: [WindowInfo], contentWidth: CGFloat, columns: Int) -> BentoLayout {
        let baseHeight = CGFloat(SwitchPreferences.shared.thumbnailHeight)
        var hasher = Hasher()
        hasher.combine(contentWidth)
        hasher.combine(columns)
        hasher.combine(baseHeight)
        for window in list {
            hasher.combine(window.id)
            hasher.combine(window.bounds.width)
            hasher.combine(window.bounds.height)
        }
        let key = hasher.finalize()
        if let cache = bentoCache, cache.key == key { return cache.layout }
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 1728, height: 1117)
        let inputs = list.map { window in
            BentoInput(
                windowSize: window.bounds.size,
                weight: BentoImportance.weight(
                    bundleID: window.bundleID,
                    appName: window.appName,
                    windowSize: window.bounds.size,
                    screenSize: screen
                )
            )
        }
        let config = BentoConfig(
            containerWidth: contentWidth,
            columns: columns,
            spacing: PickerLayout.gridSpacing,
            tilePadding: PickerLayout.tilePadding,
            baseThumbHeight: baseHeight,
            chromeHeight: PickerLayout.tileExtraHeight
        )
        let layout = BentoLayout.make(inputs: inputs, config: config)
        bentoCache = (key, layout)
        return layout
    }

    func navigateBento(_ direction: HotkeyManager.Direction, count: Int) {
        let layout = bentoLayout(for: filteredWindows, contentWidth: bentoContentWidth, columns: bentoColumns)
        let target: BentoDirection
        switch direction {
        case .left: target = .left
        case .right: target = .right
        case .up: target = .up
        case .down: target = .down
        }
        if let next = layout.neighbor(of: selected, target) {
            selected = next
            return
        }
        switch direction {
        case .left: selected = (selected - 1 + count) % count
        case .right: selected = (selected + 1) % count
        case .up, .down: break
        }
    }
}
