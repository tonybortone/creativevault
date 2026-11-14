import CreativeVaultCore
import SwiftUI

/// 25 Trial ended: the library stays readable, saving needs a licence.
struct TrialEndedDialog: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 414) {
            DialogIcon(symbol: "lock", tones: .blue).padding(.bottom, 16)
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
                Button("Unlock for \(Licence.price)") { model.dialog = .licenceKey }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .focused($focus)
            }
            .padding(.bottom, 16)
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
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.accentGreenText)
                .accessibilityHidden(true)
            Text(text).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
        }
    }
}

/// "I have a licence key". Keys are checked once online, then offline.
struct LicenceKeyDialog: View {
    @Environment(AppModel.self) private var model
    @ViewState private var key = ""
    @ViewState private var error: String?
    @ViewState private var checking = false
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 420) {
            DialogIcon(symbol: "key", tones: .blue).padding(.bottom, 16)
            Text("Enter your licence key")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 12)
            Text("Your key arrives by email after you pay \(Licence.price) once. It works on up to \(Licence.maxMacs) Macs.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            CVTextField(placeholder: "Licence key", text: $key, focused: focus)
                .focused($focus)
                .onSubmit(activate)
                .padding(.bottom, 12)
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
                Button(checking ? "Checking…" : "Activate", action: activate)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(checking || key.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 8)
        }
        .onAppear { focus = true }
    }

    private func activate() {
        guard !checking else { return }
        checking = true
        Task {
            let message = await model.activateLicence(key: key)
            checking = false
            if let message {
                error = message
            } else {
                withCVAnimation { model.dialog = nil }
                model.show(Toast(style: .success, message: "CreativeVault is unlocked. Thank you."))
            }
        }
    }
}
