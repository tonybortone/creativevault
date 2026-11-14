import CreativeVaultCore
import SwiftUI

/// Under a save: up to 8 saves that look like it, from any site, closest first. Found on this
/// Mac with Vision feature prints; nothing leaves the Mac.
struct MoreLikeThis: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    private var hits: [SearchHit] {
        _ = model.searchRevision
        return model.searchIndex.lookalikes(of: item.id, limit: 8)
    }

    var body: some View {
        let hits = self.hits
        if !hits.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("More like this")
                        .textStyle(.label)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Show all") { model.findSimilar(item) }
                        .buttonStyle(LinkButtonStyle(color: Theme.accentBlueText))
                        .accessibilityLabel("Show all saves that look like \(item.title)")
                }
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(hits) { hit in
                            LookalikeTile(item: hit.item)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.never)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("More like this")
        }
    }
}

private struct LookalikeTile: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var hovering = false

    var body: some View {
        Button { model.open(item) } label: {
            VStack(alignment: .leading, spacing: 8) {
                SavePreview(item: item, colourful: model.config.colourfulPreviews, iconSize: 18)
                    .frame(width: 136, height: 86)
                    .background(Theme.surfaceCard)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(hovering ? Theme.lineStrong : Theme.lineHairline))
                HStack(spacing: 6) {
                    Favicon(url: item.faviconURL, domain: item.domain, size: 14)
                    Text(item.title)
                        .textStyle(.micro)
                        .foregroundStyle(hovering ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: 136, alignment: .leading)
            }
            .contentShape(Rectangle())
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { ItemMenuItems(item: item) }
        .accessibilityLabel("\(item.title), \(item.kind.displayName) from \(item.domain)")
        .accessibilityHint("Opens the save")
    }
}

/// "Looks like a save you already have": quiet, with Keep both and Open the other.
struct DuplicateNoticeView: View {
    @Environment(AppModel.self) private var model
    let match: DuplicateGuard.Match

    var body: some View {
        if let newItem = model.item(id: match.newID), let other = model.item(id: match.existingID) {
            HStack(spacing: 12) {
                SavePreview(item: other, colourful: model.config.colourfulPreviews, iconSize: 12)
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
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Looks like a save you already have")
        }
    }
}
