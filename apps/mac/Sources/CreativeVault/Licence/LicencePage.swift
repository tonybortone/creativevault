import CreativeVaultCore
import SwiftUI

/// Settings › Licence: the status, the free saves used, Unlock and Restore purchase, and This Mac
/// with its licence key and Deactivate this Mac (docs/spec.md, section 7).
struct LicencePage: View {
    @Environment(AppModel.self) private var model

    /// What the page shows, from the record and this Mac.
    enum State: Equatable {
        case trial, trialEnded
        /// Licensed with an activation made on this Mac (or one that never moves, see `licenceMovedHere`).
        case licensedHere(ActivationRecord)
        /// Licensed with a record from another Mac, not added to the licence yet.
        case movedHere
        /// As `movedHere`, and Polar said all 3 Macs are in use.
        case macsInUse
        /// An online check turned this Mac off: the trial counter applies again.
        case turnedOff(ActivationRecord.Rejection.Reason)
        case owner
        case unreadable
    }

    private var state: State {
        if model.licenceStore.ownerBuild { return .owner }
        switch model.licenceStatus {
        case .unreadable:
            return .unreadable
        case .licensed:
            guard let record = model.licence.activation else { return .owner }
            if record.pendingRejection?.reason == .macsInUse { return .macsInUse }
            return model.licenceMovedHere ? .movedHere : .licensedHere(record)
        case .trial, .trialEnded:
            if let off = model.licence.turnedOff { return .turnedOff(off.reason) }
            return model.licenceStatus == .trialEnded ? .trialEnded : .trial
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            licenceCard
            if case .macsInUse = state {
                Banner(style: .warning, title: LicenceDisplay.macsInUseBannerTitle, message: LicenceDisplay.macsInUseBannerMessage,
                       actionTitle: model.purchasePageURL == nil ? nil : "Open purchase page", action: { model.openPurchasePage() })
            }
            if case .turnedOff(let reason) = state {
                Banner(style: .info, title: LicenceDisplay.turnedOffTitle, message: LicenceDisplay.turnedOffBannerMessage(reason),
                       actionTitle: "Restore purchase", action: { model.restorePurchase() })
            }
            thisMac
            if !model.isDismissed("privacy") {
                Banner(style: .info, title: "Only you have your saves.", message: "They stay in your library folder. No account, no analytics.", onClose: { model.dismiss("privacy") })
            }
        }
    }

    // MARK: Licence card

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
            switch state {
            case .unreadable:
                Button("Try again") { model.refreshLicence() }
                    .buttonStyle(PillButtonStyle(kind: .primary))
            case .trial, .trialEnded, .turnedOff:
                HStack(spacing: 16) {
                    Button("Unlock for \(Licence.price)") { model.unlock() }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                    HStack(spacing: 6) {
                        Text("Already bought?").textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                        Button("Restore purchase") { model.restorePurchase() }
                            .buttonStyle(LinkButtonStyle())
                    }
                }
            case .licensedHere, .movedHere, .macsInUse, .owner:
                EmptyView()
            }
        }
        .padding(20)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Theme.lineStrong))
    }

    private var statusTitle: String {
        switch state {
        case .owner: return "Unlocked \u{00B7} owner build"
        case .licensedHere, .movedHere, .macsInUse: return "Unlocked \u{00B7} thank you"
        case .unreadable: return "Couldn\u{2019}t check your licence"
        case .trial, .trialEnded, .turnedOff:
            switch model.licenceStatus {
            case .trial(_, let left): return "Free trial \u{00B7} \(left) of \(Licence.freeSaves) saves left"
            default: return "Free trial ended \u{00B7} \(Licence.freeSaves) of \(Licence.freeSaves) saves used"
            }
        }
    }

    private var progress: Double {
        model.licenceStatus == .licensed ? 1 : min(1, Double(model.licence.savesMade) / Double(Licence.freeSaves))
    }

    // MARK: This Mac

    private var thisMac: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "This Mac")
            HStack(spacing: 12) {
                AppIconImage(.laptop, size: 19)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.machineName).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                    Text(thisMacSubtitle)
                        .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if case .licensedHere = state, model.canDeactivateThisMac {
                    Button("Deactivate this Mac") { model.askToDeactivate() }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
            }
            .padding(16)
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
            if showsAllMacsLink, model.purchasePageURL != nil {
                HStack(spacing: 6) {
                    Text(LicenceDisplay.allMacsCaption)
                        .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open purchase page") { model.openPurchasePage() }
                        .buttonStyle(LinkButtonStyle())
                }
            }
        }
    }

    private var thisMacSubtitle: String {
        switch state {
        case .licensedHere(let record):
            LicenceDisplay.thisMacLicensed(key: record.key, lastValidatedAt: record.lastValidatedAt, now: LicenceClock.live(), calendar: .current)
        case .movedHere, .macsInUse:
            LicenceDisplay.thisMacMoved
        case .owner:
            LicenceDisplay.thisMacOwner
        case .trial, .trialEnded, .turnedOff, .unreadable:
            LicenceDisplay.thisMacTrial
        }
    }

    private var showsAllMacsLink: Bool {
        switch state {
        case .licensedHere, .movedHere, .macsInUse: true
        default: false
        }
    }
}
