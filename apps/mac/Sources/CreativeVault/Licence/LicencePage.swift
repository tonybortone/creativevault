import CreativeVaultCore
import SwiftUI

/// 22 Settings › Licence and profile.
struct LicencePage: View {
    @Environment(AppModel.self) private var model
    @ViewState private var editingProfile = false
    @ViewState private var name = ""
    @ViewState private var email = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            profile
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
                    Button("Restore purchase") { model.dialog = .licenceKey }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                .padding(16)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
            }
            if !model.isDismissed("no-account") {
                Banner(style: .info, title: "No account, no cloud", message: "Your library lives in a folder on your Mac. We never see your saves.", onClose: { model.dismiss("no-account") })
            }
        }
    }

    @ViewBuilder
    private var profile: some View {
        HStack(spacing: 16) {
            Avatar(name: model.config.profileName ?? "")
            if editingProfile {
                VStack(spacing: 8) {
                    TextField("Your name", text: $name).textFieldStyle(.roundedBorder)
                    TextField("Email for your receipt", text: $email).textFieldStyle(.roundedBorder)
                }
                Button("Save") {
                    model.updateConfig {
                        $0.profileName = name.isEmpty ? nil : name
                        $0.profileEmail = email.isEmpty ? nil : email
                    }
                    editingProfile = false
                }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.config.profileName ?? "Add your name").textStyle(.callout).foregroundStyle(Theme.textPrimary)
                    Text("\(model.config.profileEmail ?? "No email") · used only for your receipt")
                        .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Button("Edit") {
                    name = model.config.profileName ?? ""
                    email = model.config.profileEmail ?? ""
                    editingProfile = true
                }
                .buttonStyle(PillButtonStyle(kind: .secondary))
            }
        }
        .padding(16)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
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
                ForEach(["Unlimited saves", "Motion capture", "AI connections", "All 1.x updates", "Up to \(Licence.maxMacs) Macs"], id: \.self) { CheckLine(text: $0) }
            }
            if model.licenceStatus == .unreadable {
                Button("Try again") { model.refreshLicence() }
                    .buttonStyle(PillButtonStyle(kind: .primary))
            } else if model.licenceStatus != .licensed {
                HStack(spacing: 12) {
                    Button("Unlock for \(Licence.price)") { model.dialog = .licenceKey }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                    Button { model.dialog = .licenceKey } label: { Label("I have a licence key", systemImage: "key") }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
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
        case .unreadable: "Couldn\u{2019}t read your licence, try again"
        }
    }

    private var progress: Double {
        model.licenceStatus == .licensed ? 1 : min(1, Double(model.licence.savesMade) / Double(Licence.freeSaves))
    }
}
