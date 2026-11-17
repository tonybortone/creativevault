import CreativeVaultCore
import SwiftUI

/// 25 Trial ended: the library stays readable, saving needs a licence.
struct TrialEndedDialog: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 414) {
            DialogIcon(icon: .lock, tones: .blue).padding(.bottom, 16)
            Text("You\u{2019}ve used your \(Licence.freeSaves) free saves")
                .textStyle(.headline)
                .foregroundStyle(Theme.textPrimary)
                .padding(.bottom, 12)
            Text("Everything you saved stays here. You can still open, search and copy it. Unlock to keep saving.")
                .textStyle(.labelRegular)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            VStack(alignment: .leading, spacing: 12) {
                CheckLine(text: "Unlimited saves")
                CheckLine(text: "All 1.x updates, on up to \(Licence.maxMacs) Macs")
                Text(Licence.comingNext)
                    .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.control))
            .padding(.bottom, 16)
            HStack(spacing: 12) {
                Spacer()
                Button("Not now") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Unlock for \(Licence.price)") { model.unlock() }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .focused($focus)
            }
            .padding(.bottom, 16)
            HStack(spacing: 6) {
                Text("Already bought?").textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                Button("Restore purchase") { model.restorePurchase() }
                    .buttonStyle(LinkButtonStyle())
            }
            .padding(.bottom, 12)
            Text("One payment, no subscription")
                .textStyle(.caption)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textTertiary)
        }
        .onAppear { focus = true }
    }
}

struct CheckLine: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            AppIconImage(.check, size: 14)
                .foregroundStyle(Theme.accentGreenText)
                .accessibilityHidden(true)
            Text(text).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
        }
    }
}

/// Restore purchase: the licence key activates this Mac, checked with Polar when Activate is
/// clicked and then about once a day. When all 3 Macs are in use, the same dialog says so and
/// offers Try again.
struct RestorePurchaseDialog: View {
    @Environment(AppModel.self) private var model
    let afterUnlock: Bool
    @ViewState private var key = ""
    @ViewState private var error: String?
    @ViewState private var checking = false
    @ViewState private var macsInUse = false
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 440) {
            if macsInUse { macsInUseContent } else { keyContent }
        }
        .onAppear {
            if key.isEmpty, let off = model.licence.turnedOff { key = off.key }
            focus = true
        }
    }

    private var keyContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            DialogIcon(icon: .key, tones: .blue).padding(.bottom, 16)
            Text("Restore your purchase")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 12)
            // The line names Find my key, so it shows only when that link does.
            if afterUnlock, model.purchasePageURL != nil {
                Text(LicenceDisplay.restoreAfterUnlock)
                    .textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
            Text(LicenceDisplay.restoreBody(macName: model.machineName))
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            CVTextField(placeholder: "Licence key", text: $key, focused: focus)
                .focused($focus)
                .onSubmit(activate)
                .padding(.bottom, 12)
            errorLine
            if model.purchasePageURL != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Button("Find my key") { model.openPurchasePage() }
                        .buttonStyle(LinkButtonStyle())
                    Text(LicenceDisplay.findMyKeyCaption)
                        .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 12)
            }
            Text(LicenceDisplay.privacyCaption)
                .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                    .disabled(checking)
                Button(checking ? "Checking\u{2026}" : "Activate", action: activate)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(checking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var macsInUseContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            DialogIcon(icon: .laptop, tones: .orange).padding(.bottom, 16)
            Text(LicenceDisplay.macsInUseTitle)
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 12)
            Text(LicenceDisplay.macsInUseBody)
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            Text(LicenceDisplay.macsInUseCaption)
                .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            errorLine
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                    .disabled(checking)
                if model.purchasePageURL != nil {
                    Button("Open purchase page") { model.openPurchasePage() }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                Button(checking ? "Checking\u{2026}" : "Try again", action: activate)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(checking)
            }
        }
    }

    @ViewBuilder
    private var errorLine: some View {
        if let error {
            Text(error)
                .textStyle(.caption)
                .foregroundStyle(Theme.accentRedText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private func activate() {
        guard !checking else { return }
        checking = true
        model.dialogBusy = true
        error = nil
        Task {
            let result = await model.activateLicence(key: key)
            checking = false
            model.dialogBusy = false
            switch result {
            case .unlocked:
                // Close this dialog only, never one opened meanwhile.
                if case .restorePurchase? = model.dialog { withCVAnimation { model.dialog = nil } }
                model.show(Toast(style: .success, message: "CreativeVault is unlocked. Thank you."))
            case .macsInUse:
                withCVAnimation { macsInUse = true }
            case .failed(let message):
                withCVAnimation { macsInUse = false }
                error = message
            }
        }
    }
}

/// Deactivate this Mac: frees one of the 3 Macs. The library stays.
struct DeactivateMacDialog: View {
    @Environment(AppModel.self) private var model
    @ViewState private var error: String?
    @ViewState private var working = false
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 420) {
            DialogIcon(icon: .laptop, tones: .blue).padding(.bottom, 16)
            Text("Deactivate this Mac?")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 12)
            Text(LicenceDisplay.deactivateBody)
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            if let error {
                Text(error)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.accentRedText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                    .focused($focus)
                    .disabled(working)
                Button("Deactivate", action: deactivate)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .disabled(working)
            }
        }
        .onAppear { focus = true }
    }

    private func deactivate() {
        guard !working else { return }
        working = true
        model.dialogBusy = true
        error = nil
        Task {
            let message = await model.deactivateThisMac()
            working = false
            model.dialogBusy = false
            if let message {
                error = message
            } else {
                // Close this dialog only, never one opened meanwhile.
                if case .deactivateMac? = model.dialog { withCVAnimation { model.dialog = nil } }
                model.show(Toast(style: .success, message: LicenceDisplay.deactivatedToast))
            }
        }
    }
}

/// Shown once after an online check turned this Mac's licence off.
struct LicenceTurnedOffDialog: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: Bool

    private var reason: ActivationRecord.Rejection.Reason { model.licence.turnedOff?.reason ?? .notActive }

    var body: some View {
        DialogCard(width: 420) {
            DialogIcon(icon: .lock, tones: .blue).padding(.bottom, 16)
            Text(LicenceDisplay.turnedOffTitle)
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 12)
            Text(LicenceDisplay.turnedOffDialogBody(reason))
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            if let line = LicenceDisplay.freeSavesLine(model.licenceStatus.freeSavesLeft ?? 0) {
                Text(line)
                    .textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                    .padding(.bottom, 12)
            }
            HStack(spacing: 12) {
                Spacer()
                Button("Not now") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Restore purchase") { model.restorePurchase() }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .focused($focus)
            }
            .padding(.top, 4)
        }
        .onAppear { focus = true }
    }
}
