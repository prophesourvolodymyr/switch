import AppKit
import SwiftUI

struct NamingSession: Equatable {
    var draft: SavedWindowDraft
    var existingID: UUID?
    var names: [String]
    var text = ""
    var note: String?
    var origin: CGRect?
    var image: NSImage?
    var imageIsCapture: Bool
}

extension SwitchModel {
    var launcherContext: LauncherContext {
        var list = windows
        if let full = WindowStore.shared.current?.windows.allWindows {
            let known = Set(list.map(\.id))
            list += full.filter { !known.contains($0.id) }
        }
        return LauncherContext(windows: list, browserTabs: browserTabs, rank: TabRecency.shared.rank, tabIndex: tabIndex)
    }

    var movesSuggestions: Bool {
        !tabWidgetActive && zone == .windows && filteredWindows.isEmpty && !suggestions.isEmpty
    }

    func refreshLauncherState() {
        let text = filterText
        guard !text.isEmpty else {
            if launcherHit != nil { launcherHit = nil }
            if !suggestions.isEmpty { suggestions = [] }
            return
        }
        var hit: LauncherHit?
        if launcherHitDismissedFor != text, let saved = SavedWindowStore.shared.match(name: text) {
            hit = LauncherResolver.hit(saved, name: text, context: launcherContext)
        }
        if hit != launcherHit { launcherHit = hit }
        let next: [ProjectRecord]
        if hit == nil, filteredWindows.isEmpty, !tabWidgetActive, SwitchPreferences.shared.rememberProjects {
            next = ProjectHistory.shared.suggestions(for: text, windows: windows)
        } else {
            next = []
        }
        if next != suggestions {
            suggestions = next
            suggestionSelected = min(suggestionSelected, max(next.count - 1, 0))
        }
    }

    func moveSuggestion(_ step: Int) {
        let n = suggestions.count
        guard n > 0 else { return }
        suggestionSelected = ((suggestionSelected + step) % n + n) % n
    }

    func dismissLauncherHit() {
        guard launcherHit != nil else { return }
        launcherHitDismissedFor = filterText
        launcherHit = nil
    }

    func runLauncher(_ hit: LauncherHit) {
        let windows = launcherContext.windows
        let tabsPending = hit.saved.kind == .project
            && windows.contains { $0.bundleID == hit.saved.bundleID && !$0.isWindowless && tabIndex[$0.id] == nil }
        LauncherOpener.perform(hit, bringHere: mode != .spaces, verifyTabs: !browserTabsFresh || tabsPending, windows: windows)
        if case .focusWindow = hit.action {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { WindowStore.shared.refresh() }
        }
        cancel()
    }

    func openSuggestion(_ index: Int) {
        guard suggestions.indices.contains(index) else { return }
        suggestionSelected = index
        commitAndDismiss?()
    }

    private func namingTarget() -> (draft: SavedWindowDraft, image: NSImage?, isCapture: Bool)? {
        if tabWidgetActive {
            guard filteredTabCards.indices.contains(tabCardSelected) else { return nil }
            let card = filteredTabCards[tabCardSelected]
            switch card.source {
            case .tab(let tab):
                let image = TabImageCache.shared.image(for: tab.imageKey) ?? card.windowID.flatMap { thumbnails[$0] }
                return (LauncherCapture.draft(for: tab, browserTabs: browserTabs), image, image != nil)
            case .window(let window):
                let image = thumbnails[window.id]
                return (LauncherCapture.draft(for: window, browserTabs: browserTabs), image, image != nil)
            }
        }
        if zone == .tabs, levelTabs.indices.contains(tabSelected) {
            let tab = levelTabs[tabSelected]
            let image = TabImageCache.shared.image(for: tab.imageKey)
            return (LauncherCapture.draft(for: tab, browserTabs: browserTabs), image, image != nil)
        }
        if zone == .launcher, launcherApps.indices.contains(launcherSelected) {
            let app = launcherApps[launcherSelected]
            return (LauncherCapture.draft(for: app), app.icon, false)
        }
        guard let window = selectedWindow else { return nil }
        let image = thumbnails[window.id]
        return (LauncherCapture.draft(for: window, browserTabs: browserTabs), image, image != nil)
    }

    func beginNaming() {
        guard visible, naming == nil else { return }
        guard let target = namingTarget(), beginTextCapture?() == true else {
            NSSound.beep()
            return
        }
        let existing = SavedWindowStore.shared.existing(for: target.draft)
        naming = NamingSession(
            draft: target.draft,
            existingID: existing?.id,
            names: existing?.names ?? [],
            origin: selectedCardFrame,
            image: target.image,
            imageIsCapture: target.isCapture
        )
    }

    func cancelNaming() {
        guard naming != nil else { return }
        naming = nil
        endTextCapture?()
    }

    func namingInput(_ key: HotkeyManager.NamingKey) {
        guard var session = naming else { return }
        switch key {
        case .escape:
            cancelNaming()
            return
        case .backspace:
            if !session.text.isEmpty {
                session.text.removeLast()
            } else if !session.names.isEmpty {
                session.names.removeLast()
            }
            session.note = nil
        case .character(let c):
            if c == "," {
                addDraftName(to: &session)
            } else if c.isNumber {
                session.note = "Digits pick windows by number, so names use letters, spaces, - and ."
            } else if LauncherNames.isTypable(c), session.text.count < LauncherNames.maxLength {
                if c == " ", session.text.isEmpty || session.text.hasSuffix(" ") { break }
                session.text.append(c)
                session.note = nil
            }
        case .commit:
            if !addDraftName(to: &session) {
                if session.names.isEmpty {
                    session.note = "Type a name first"
                } else {
                    naming = session
                    finishNaming()
                    return
                }
            }
        }
        if session.note == nil { session.note = conflictNote(for: session) }
        naming = session
    }

    @discardableResult
    private func addDraftName(to session: inout NamingSession) -> Bool {
        guard let name = LauncherNames.clean(session.text) else {
            session.text = ""
            return false
        }
        session.text = ""
        guard session.names.count < LauncherNames.maxPerWindow else {
            session.note = "Up to \(LauncherNames.maxPerWindow) names"
            return true
        }
        let key = LauncherNames.key(name)
        if !session.names.contains(where: { LauncherNames.key($0) == key }) {
            session.names.append(name)
            if let owner = SavedWindowStore.shared.owner(ofName: name, excluding: session.existingID) {
                session.note = "“\(name)” moves here from \(owner.displayName)"
            }
        }
        return true
    }

    private func conflictNote(for session: NamingSession) -> String? {
        guard let name = LauncherNames.clean(session.text),
              let owner = SavedWindowStore.shared.owner(ofName: name, excluding: session.existingID) else { return nil }
        return "“\(name)” moves here from \(owner.displayName)"
    }

    func finishNaming() {
        guard let session = naming, !session.names.isEmpty else { return }
        let store = SavedWindowStore.shared
        let saved = store.save(draft: session.draft, names: session.names, replacing: session.existingID)
        if let saved, session.imageIsCapture, let image = session.image, SwitchPreferences.shared.capturesWindows {
            store.savePreview(image, for: saved.id)
        }
        naming = nil
        endTextCapture?()
        refreshLauncherState()
        showToast(saved.map { "Saved as " + $0.names.joined(separator: ", ") } ?? "Could not save")
    }

    func showToast(_ text: String) {
        savedToastWork?.cancel()
        savedToast = text
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.savedToast = nil }
        }
        savedToastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }
}
