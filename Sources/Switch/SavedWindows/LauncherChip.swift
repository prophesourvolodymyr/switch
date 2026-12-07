import SwiftUI

struct LauncherChip: View {
    @ObservedObject private var prefs = SwitchPreferences.shared
    let hit: LauncherHit

    var body: some View {
        let icon = AppIcons.icon(bundleID: hit.saved.bundleID, pid: 0)
        HStack(spacing: 8) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
            }
            Text(hit.verb)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(.white)
            Text(hit.target)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.86))
                .lineLimit(1)
                .truncationMode(.middle)
            Image(systemName: "return")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.72))
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .frame(maxWidth: 380)
        .fixedSize(horizontal: true, vertical: false)
        .background(Capsule().fill(prefs.accent.color.opacity(0.55)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8))
    }
}
