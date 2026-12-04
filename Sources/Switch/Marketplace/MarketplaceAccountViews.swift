import SwiftUI

extension MarketplacePlan {
    var tint: Color {
        switch self {
        case .free: Color.white
        case .plus: ToshIconFamily.blue.color
        case .premium: ToshIconFamily.amber.color
        }
    }
}

struct MarketplaceChip: View {
    let label: String
    var symbol: String?
    var tint: Color = Color.white

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .heavy))
            }
            Text(label)
                .font(.system(size: 10.5, weight: .heavy))
                .lineLimit(1)
        }
        .foregroundStyle(tint == Color.white ? Color.white.opacity(0.82) : tint)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Capsule().fill(tint == Color.white ? Color.white.opacity(0.10) : tint.opacity(0.18)))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

struct MarketplaceAvatar: View {
    let account: MarketplacePreviewAccount
    var size: CGFloat = 34

    var body: some View {
        let color = account.family.color
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [color, color.opacity(0.5)], startPoint: .top, endPoint: .bottom))
            Circle()
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
            if let initials = account.initials {
                Text(initials)
                    .font(.system(size: size * 0.36, weight: .heavy))
                    .foregroundStyle(Color.white)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct MarketplaceAccountChips: View {
    let account: MarketplacePreviewAccount

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips(includingDeveloper: true)
            chips(includingDeveloper: false)
        }
    }

    private func chips(includingDeveloper: Bool) -> some View {
        HStack(spacing: 4) {
            if let plan = account.plan {
                MarketplaceChip(label: plan.label, tint: plan.tint)
            }
            if includingDeveloper, account.developerPublisher != nil {
                MarketplaceChip(label: "Developer", tint: ToshIconFamily.teal.color)
            }
        }
    }
}

struct MarketplaceAccountCard: View {
    let account: MarketplacePreviewAccount
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 9) {
                MarketplaceAvatar(account: account, size: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    if account.isSignedIn {
                        MarketplaceAccountChips(account: account)
                    } else {
                        Text(account.planLabel)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(SettingsStyle.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)
                    }
                }
                Spacer(minLength: 0)
                if account.isSignedIn {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(SettingsStyle.tertiary)
                } else {
                    Text("Sign in")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .toshGlass(in: Capsule(), interactive: true)
                        .fixedSize()
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(SettingsPressStyle(scale: 0.98))
        .accessibilityLabel(account.isSignedIn ? account.accessibilityLabel : "Sign in, signed out, public browsing")
        .accessibilityHint("Opens the test account chooser. Local preview only.")
    }
}

struct MarketplaceAccountChooser: View {
    @Binding var state: MarketplacePreviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Test accounts")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .accessibilityAddTraits(.isHeader)
                Text(MarketplacePreviewAccount.chooserNote)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 6) {
                ForEach(MarketplacePreviewAccount.testAccounts) { account in
                    MarketplaceChooserRow(account: account, isActive: state.account == account) {
                        state.selectAccount(account)
                    }
                }
            }
            HStack {
                Spacer(minLength: 0)
                Button {
                    state.selectAccount(.signedOut)
                } label: {
                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(SettingsPillButtonStyle())
                .disabled(!state.account.isSignedIn)
                .accessibilityHint("Returns to public browsing. Local preview only.")
            }
        }
        .padding(16)
        .frame(width: 330)
        .preferredColorScheme(.dark)
    }
}

private struct MarketplaceChooserRow: View {
    let account: MarketplacePreviewAccount
    let isActive: Bool
    let action: () -> Void

    private var summary: String {
        let updates = account.updateCount
        return updates == 0 ? account.libraryLabel : "\(account.libraryLabel) · \(updates) \(updates == 1 ? "update" : "updates")"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MarketplaceAvatar(account: account, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white)
                    if let email = account.email {
                        Text(email)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(SettingsStyle.secondary)
                    }
                    HStack(spacing: 4) {
                        MarketplaceAccountChips(account: account)
                        Text(summary)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SettingsStyle.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .opacity(isActive ? 1 : 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(isActive ? 0.12 : 0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(SettingsPressStyle(scale: 0.98))
        .accessibilityLabel(account.accessibilityLabel)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
