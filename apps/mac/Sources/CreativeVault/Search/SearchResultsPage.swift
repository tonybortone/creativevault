import CreativeVaultCore
import SwiftUI

/// Saves found by words, a colour or by look, as the grid with a reason chip on each card.
/// Opened from ⌘K (Show all results), an Option click on a swatch, or Find similar.
struct SearchResultsPage: View {
    @Environment(AppModel.self) private var model
    let query: ResultsQuery
    @FocusState private var focused: String?

    private var hits: [SearchHit] {
        _ = model.searchRevision
        return model.results(for: query)
    }

    private var colour: String? {
        if case .text(let text) = query { return SearchText.colourQuery(text) }
        return nil
    }

    private var source: SavedItem? {
        if case .similar(let id) = query { return model.item(id: id) }
        return nil
    }

    var body: some View {
        let hits = self.hits
        VStack(spacing: 0) {
            PanelToolbar(title: toolbarTitle, onBack: { model.closeResults() }) {
                CaptureButton()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PageHeading(title: title, subtitle: subtitle(hits.count)) {
                        if let colour {
                            Circle()
                                .fill(Color(hex: colour))
                                .frame(width: 40, height: 40)
                                .overlay(Circle().strokeBorder(Theme.lineHairline))
                                .accessibilityHidden(true)
                        } else if let source {
                            SavePreview(item: source, iconSize: 16)
                                .frame(width: 72, height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineHairline))
                        }
                    }
                    if let progress = model.indexProgress {
                        IndexingNote(progress: progress)
                    }
                    if hits.isEmpty {
                        emptyState
                    } else {
                        let size = model.cardSize
                        let items = hits.map(\.item)
                        // Best match first: the page's sort does not apply here.
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: size.minimum, maximum: size.maximum), spacing: size.spacing, alignment: .top)], alignment: .leading, spacing: size.rowSpacing) {
                            ForEach(hits) { hit in
                                SaveCard(item: hit.item, items: items, focused: $focused, reason: hit.reason)
                            }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
    }

    private var toolbarTitle: String {
        switch query {
        case .text: "Search"
        case .similar: "Find Similar"
        }
    }

    private var title: String {
        switch query {
        case .text(let text): colour ?? "\u{201C}\(text)\u{201D}"
        case .similar: "Like \u{201C}\(source?.title ?? "this save")\u{201D}"
        }
    }

    private func subtitle(_ count: Int) -> String {
        switch query {
        case .text where colour != nil: count == 0 ? "No saves with a close colour" : "\(Formatting.saves(count)) with a close colour, closest first"
        case .text: count == 0 ? "No saves match" : "\(Formatting.saves(count)), best match first"
        case .similar: count == 0 ? "No lookalikes yet" : "\(Formatting.saves(count)) that look alike, from any site, closest first"
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text(emptyTitle)
                .textStyle(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(emptyMessage)
                .textStyle(.callout).fontWeight(.regular)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button("Back") { model.closeResults() }
                .buttonStyle(PillButtonStyle(kind: .secondary))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    private var emptyTitle: String {
        switch query {
        case .similar(let id) where !model.searchIndex.hasLooked(at: id): return "CreativeVault is still looking at this save"
        case .similar: return "Nothing looks like this save"
        case .text: return colour == nil ? "No saves match" : "No saves have a close colour"
        }
    }

    private var emptyMessage: String {
        switch query {
        case .similar(let id) where !model.searchIndex.hasLooked(at: id):
            "Saves that look like it show up here in a moment. Everything is read on this Mac."
        case .similar:
            "None of your other saves look like it yet. Save more from any site and check again."
        case .text where colour != nil:
            "Try a nearby colour or a colour word, such as indigo, dark or warm."
        case .text:
            "Try a colour such as #5E6AD2 or indigo, a font such as Inter, or words from a picture."
        }
    }
}

/// "Reading saves 12%": the Mac is still looking at saves, so results can grow.
struct IndexingNote: View {
    let progress: DerivedIndexer.Progress
    /// The sidebar's short form.
    var compact = false

    private var percent: Int { progress.total == 0 ? 100 : Int((100 * Double(progress.done) / Double(progress.total)).rounded(.down)) }

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                .progressViewStyle(.linear)
                .controlSize(.small)
                .frame(width: compact ? 40 : 64)
            Text(compact
                ? "Reading saves \(percent)%"
                : "Still reading your saves (\(percent)%), more may appear")
                .textStyle(.caption).fontWeight(.regular)
                .foregroundStyle(Theme.textTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reading saves, \(percent) percent done")
    }
}
