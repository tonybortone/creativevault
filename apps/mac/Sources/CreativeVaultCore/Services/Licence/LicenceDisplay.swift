import Foundation

/// The words of Settings › Licence and its dialogs that depend on the record or on Polar's answer,
/// in Core so the exact strings are tested (docs/spec.md, section 7).
public enum LicenceDisplay {
    /// The This Mac row, licensed on this Mac: "Licence key ••••E304 · checked today".
    public static func thisMacLicensed(key: String, lastValidatedAt: Date?, now: Date, calendar: Calendar) -> String {
        "Licence key " + keyHint(key) + " \u{00B7} " + checked(lastValidatedAt, now: now, calendar: calendar)
    }

    public static let thisMacTrial = "Your licence can be used on up to \(Licence.maxMacs) Macs"
    public static let thisMacMoved = "CreativeVault adds this Mac to your licence the next time it\u{2019}s online."
    public static let thisMacOwner = "This build is tied to this Mac. No key needed."
    public static let allMacsCaption = "Your licence works on up to \(Licence.maxMacs) Macs. To see them all, click Open purchase page."

    public static let macsInUseBannerTitle = "All \(Licence.maxMacs) Macs are in use"
    public static let macsInUseBannerMessage = "This Mac can\u{2019}t join your licence yet. Deactivate a Mac you no longer use on your purchase page."

    public static let turnedOffTitle = "This Mac\u{2019}s licence was turned off"

    /// The Licence page banner after an online check turned this Mac off.
    public static func turnedOffBannerMessage(_ reason: ActivationRecord.Rejection.Reason) -> String {
        switch reason {
        case .notActive: "It was deactivated on your purchase page, or the purchase is no longer active."
        case .macsInUse: "All \(Licence.maxMacs) Macs were in use, so this Mac couldn\u{2019}t join your licence."
        }
    }

    /// The one time dialog after an online check turned this Mac off.
    public static func turnedOffDialogBody(_ reason: ActivationRecord.Rejection.Reason) -> String {
        turnedOffBannerMessage(reason) + " Everything you saved stays here to open, search and copy."
    }

    /// The dialog's extra line when free saves are left: "You have 1 free save left."
    public static func freeSavesLine(_ left: Int) -> String? {
        guard left > 0 else { return nil }
        return "You have \(left == 1 ? "1 free save" : "\(left) free saves") left."
    }

    // MARK: Restore purchase

    public static let restoreAfterUnlock = "After you pay, your key is on your purchase page. Click Find my key, then paste it here."

    public static func restoreBody(macName: String) -> String {
        "Paste your licence key. It works on up to \(Licence.maxMacs) Macs, and this one appears as \u{201C}\(macName)\u{201D} on your purchase page."
    }

    public static let findMyKeyCaption = "Opens your purchase page at Polar. Sign in with the email you paid with to see your key."
    public static let privacyCaption = "To check your key, CreativeVault sends it, this Mac\u{2019}s name, a code made from this Mac and the app version to Polar when you click Activate, then about once a day. Nothing about your saves is sent."

    public static let macsInUseTitle = "All \(Licence.maxMacs) Macs are in use"
    public static let macsInUseBody = "Your key is already active on \(Licence.maxMacs) Macs. Open your purchase page, sign in with the email you paid with, and deactivate a Mac you no longer use. Then click Try again."
    public static let macsInUseCaption = "Still have that Mac? Open CreativeVault there and click Deactivate this Mac in Settings \u{203A} Licence. If this Mac is listed twice, deactivate the older one."

    /// The inline error under the key field for what Activate or Try again ran into.
    public static func activationMessage(_ error: LicenceActionError) -> String {
        switch error {
        case .invalidKey, .polar(.invalidRequest):
            "That doesn\u{2019}t look like a licence key. Copy it again from your purchase page, then click Activate."
        case .polar(.notFound):
            "CreativeVault couldn\u{2019}t find that key. Copy it again from your purchase page, then click Activate."
        case .polar(.keyNotActive):
            "This key is no longer active. Click Find my key to check your purchase."
        case .polar(.keyExpired):
            "This key has expired. Click Find my key to check your purchase."
        case .polar(.offline):
            "Couldn\u{2019}t check your key. Check your internet connection, then click Activate again."
        case .polar(.rateLimited):
            "Polar is busy right now. Wait a minute, then click Activate again."
        case .polar(.activationLimitReached):
            macsInUseBody
        case .storeUnavailable:
            "Couldn\u{2019}t save your licence on this Mac. Quit and reopen CreativeVault, then click Activate again."
        case .polar(.unavailable):
            LicenceError.activationUnavailable.errorDescription ?? ""
        case .polar(.server), .polar(.unreadableResponse), .polar(.notPermitted), .polar(.conditionsMismatch),
             .polar(.activationsNotSupported), .notThisMac:
            "Couldn\u{2019}t check your key just now. Click Activate again in a few minutes."
        }
    }

    // MARK: Deactivate

    public static let deactivateBody = "This frees one of your \(Licence.maxMacs) Macs. Your library stays here, ready to open, search and copy. To unlock this Mac again later, click Restore purchase."
    public static let deactivatedToast = "This Mac is deactivated. Your key is free to use on another Mac."

    public static func deactivationMessage(_ error: LicenceActionError) -> String {
        if case .polar(.offline) = error {
            return "Couldn\u{2019}t deactivate this Mac. Check your internet connection, then click Deactivate again."
        }
        return "Couldn\u{2019}t deactivate this Mac just now. Click Deactivate again in a few minutes."
    }

    /// "••••" plus the last 4 characters of the key in upper case: "••••E304". Never Polar's
    /// `display_key`.
    public static func keyHint(_ key: String) -> String {
        "\u{2022}\u{2022}\u{2022}\u{2022}" + key.trimmingCharacters(in: .whitespacesAndNewlines).suffix(4).uppercased()
    }

    /// "checked today", "checked yesterday", "checked 3 days ago" (2 to 6 days), "checked on 12 Nov"
    /// ("checked on 12 Nov 2025" in another year), "not checked online yet" for nil. A date ahead of
    /// `now` (a clock that moved) counts as today.
    public static func checked(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "not checked online yet" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "checked today"
        case 1: return "checked yesterday"
        case 2...6: return "checked \(days) days ago"
        default:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_GB")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            formatter.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
            return "checked on " + formatter.string(from: date)
        }
    }
}
