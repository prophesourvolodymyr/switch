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

    var gridStyle: PickerGridLayout.Style {
        guard !usesBento else { return .bento }
        let prefs = SwitchPreferences.shared
        let base = prefs.capturesWindows ? prefs.thumbnailHeight : SwitchPreferences.compactThumbnailHeight
        return .uniform(thumbHeight: CGFloat(base) * PickerLayout.tileScale(configured: prefs.gridColumns, count: windows.count))
    }

    var unfilteredSections: [PickerSection] {
        guard !sectionKeys.isEmpty, mode != .spaces, !SwitchPreferences.shared.widgetMode else { return [] }
        return PickerSections.grouped(windows, keys: sectionKeys, order: sectionOrder)
    }

    func gridLayout(for list: [WindowInfo], contentWidth: CGFloat, columns: Int, sections: [PickerSection]? = nil) -> PickerGridLayout {
        let sections = sections ?? self.sections
        let baseHeight = CGFloat(SwitchPreferences.shared.thumbnailHeight)
        let style = gridStyle
        var hasher = Hasher()
        hasher.combine(contentWidth)
        hasher.combine(columns)
        hasher.combine(baseHeight)
        hasher.combine(style)
        for section in sections {
            hasher.combine(section.key.id)
            hasher.combine(section.range.lowerBound)
            hasher.combine(section.range.upperBound)
        }
        for window in list {
            hasher.combine(window.id)
            hasher.combine(window.bounds.width)
            hasher.combine(window.bounds.height)
        }
        let key = hasher.finalize()
        if let cached = gridCache[key] { return cached }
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
        let layout = PickerGridLayout.make(inputs: inputs, sections: sections, config: config, style: style)
        if gridCache.count > 6 { gridCache.removeAll() }
        gridCache[key] = layout
        return layout
    }

    func navigateGrid(_ direction: HotkeyManager.Direction, count: Int) {
        let layout = gridLayout(for: filteredWindows, contentWidth: bentoContentWidth, columns: bentoColumns)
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
