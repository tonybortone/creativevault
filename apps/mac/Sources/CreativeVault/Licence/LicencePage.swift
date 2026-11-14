import CreativeVaultCore
import SwiftUI

/// Settings › Licence: the status, the free saves used, one Unlock button and a link for a
/// key already bought.
struct LicencePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            licenceCard
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "This Mac")
                HStack(spacing: 12) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Host.current().localizedName ?? "This Mac").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                        Text("Your licence can be used on up to \(Licence.maxMacs) Macs").textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                }
                .padding(16)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
            }
            if !model.isDismissed("privacy") {
                Banner(style: .info, title: "Only you have your saves.", message: "They stay in your library folder. No account, no analytics.", onClose: { model.dismiss("privacy") })
            }
        }
    }

    @ViewBuilder
    private var licenceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(statusTitle).textStyle(.label).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(Licence.price) once").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.textPrimary)
            }
            ProgressView(value: progress)
                .tint(model.licenceStatus == .trialEnded ? Theme.accentOrangeSolid : Theme.accentBlueSolid)
                .accessibilityLabel("Free saves used")
                .accessibilityValue("\(model.licence.savesMade) of \(Licence.freeSaves)")
            HStack(spacing: 16) {
                ForEach(["Unlimited saves", "All 1.x updates", "Up to \(Licence.maxMacs) Macs"], id: \.self) { CheckLine(text: $0) }
            }
            Text(Licence.comingNext)
                .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
            if model.licenceStatus == .unreadable {
                Button("Try again") { model.refreshLicence() }
                    .buttonStyle(PillButtonStyle(kind: .primary))
            } else if model.licenceStatus != .licensed {
                HStack(spacing: 16) {
                    Button("Unlock for \(Licence.price)") { model.dialog = .licenceKey }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                    Button("Already bought? Enter your key") { model.dialog = .licenceKey }
                        .buttonStyle(LinkButtonStyle())
                }
            }
        }
        .padding(20)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Theme.lineStrong))
    }

    private var statusTitle: String {
        switch model.licenceStatus {
        case .licensed: "Unlocked · thank you"
        case .trial(_, let left): "Free trial · \(left) of \(Licence.freeSaves) saves left"
        case .trialEnded: "Free trial ended · \(Licence.freeSaves) of \(Licence.freeSaves) saves used"
        case .unreadable: "Couldn\u{2019}t check your licence"
        }
    }

    private var progress: Double {
        model.licenceStatus == .licensed ? 1 : min(1, Double(model.licence.savesMade) / Double(Licence.freeSaves))
    }
}
