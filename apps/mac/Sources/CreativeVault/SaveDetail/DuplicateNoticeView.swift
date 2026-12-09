import CreativeVaultCore
import SwiftUI

/// "Looks like a save you already have": quiet, with Keep both and Open the other.
struct DuplicateNoticeView: View {
    @Environment(AppModel.self) private var model
    let match: DuplicateGuard.Match

    var body: some View {
        if let newItem = model.item(id: match.newID), let other = model.item(id: match.existingID) {
            HStack(spacing: 12) {
                SavePreview(item: other, iconSize: 12)
                    .frame(width: 56, height: 36)
                    .background(Theme.surfacePage)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.lineHairline))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Looks like a save you already have")
                        .textStyle(.label)
                        .foregroundStyle(Theme.textPrimary)
                    Text("\u{201C}\(newItem.title)\u{201D} \(match.exact ? "is the same as" : "looks almost the same as") \u{201C}\(other.title)\u{201D}, saved \(Formatting.spokenAge(other.createdAt)).")
                        .textStyle(.caption).fontWeight(.regular)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 12)
                Button("Keep both") { model.keepBoth(match) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                Button("Open the other") { model.openOther(match) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            // Keep both and Open the other sit on the grey notice, so they take the on card fill.
            .environment(\.onCardSurface, true)
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Looks like a save you already have")
        }
    }
}
