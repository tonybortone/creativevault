import AppKit
import CreativeVaultCore
import SwiftUI

/// A book's cover: its `cover.jpg` filling the space, or, with none, a cover typeset from the
/// tokens: the title and the author on one of the accent tones, picked by the title so a book
/// keeps its colour.
struct BookCoverView: View {
    let item: SavedItem
    /// Fill the space (the card) or show the whole picture (a thumbnail).
    var contentMode: ContentMode = .fill

    var body: some View {
        if let url = item.previewURL {
            FileImage(url: url, contentMode: contentMode) { TypesetCover(title: item.title, author: item.save.book?.authorLine, firstAuthor: item.save.book?.authorList.first) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surfaceCard)
                .clipped()
        } else {
            TypesetCover(title: item.title, author: item.save.book?.authorLine, firstAuthor: item.save.book?.authorList.first)
        }
    }
}

/// The cover of a book with no picture: an accent tone, a short rule, the title large and the
/// author at the foot, sized to the cover. A small cover (a card in the grid) sets the title in
/// SF Pro condensed at 12 or 13 points on up to four lines and the first author under it,
/// both on whole words (`CoverText`) and both inside the cover's height: short of room the
/// title gives up a line, then the author is left out. Below 56 points wide it shows the book
/// icon only, so no text is ever smaller than 12 points and none runs past the foot.
struct TypesetCover: View {
    let title: String
    let author: String?
    /// What a small cover sets at its foot instead of every author.
    var firstAuthor: String? = nil

    /// One of the accent tones, the same for a title every time.
    static func tones(for title: String) -> AccentTones {
        let all: [AccentTones] = [.blue, .green, .orange, .pink, .purple, .teal, .yellow, .indigo, .red]
        let sum = title.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return all[Int(sum % UInt32(all.count))]
    }

    /// SF Pro at `size`, condensed when asked: one font both measures and draws the lines.
    static func font(size: CGFloat, weight: NSFont.Weight, condensed: Bool) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard condensed else { return base }
        let traits: [NSFontDescriptor.TraitKey: Any] = [.weight: weight, .width: -0.2]
        return NSFont(descriptor: base.fontDescriptor.addingAttributes([.traits: traits]), size: size) ?? base
    }

    /// The gap between a small cover's lines of one block.
    private static let lineGap: CGFloat = 1

    var body: some View {
        let tones = Self.tones(for: title)
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let small = width < 120
            let spine = max(3, width * 0.035)
            let leading = small ? spine + max(6, width * 0.07) : max(10, width * 0.12)
            let trailing = small ? max(5, width * 0.06) : max(6, width * 0.08)
            let vertical = max(9, width * 0.1)
            let titleSize: CGFloat = width < 90 ? 12 : max(13, width * 0.1)
            ZStack(alignment: .topLeading) {
                tones.soft
                // The spine.
                Rectangle().fill(tones.solid).frame(width: spine)
                if width < 56 {
                    AppIconImage(.bookOpen, size: max(12, min(width, height) * 0.45))
                        .foregroundStyle(tones.text)
                        .frame(width: width, height: height)
                } else if small {
                    smallText(width: width - leading - trailing, height: height - 2 * vertical, titleSize: titleSize, rule: max(12, width * 0.16))
                        .foregroundStyle(tones.text)
                        .padding(.leading, leading)
                        .padding(.trailing, trailing)
                        .padding(.vertical, vertical)
                        .frame(width: width, height: height, alignment: .topLeading)
                } else {
                    VStack(alignment: .leading, spacing: width * 0.05) {
                        Rectangle().fill(tones.solid).frame(width: max(12, width * 0.16), height: 2)
                        Text(title)
                            .font(.system(size: titleSize, weight: .bold))
                            .tracking(-0.2)
                            .lineLimit(5)
                            // Never below 12 points.
                            .minimumScaleFactor(min(1, 12 / titleSize))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if let author {
                            Text(author)
                                .font(.system(size: max(12, width * 0.062), weight: .medium))
                                .lineLimit(2)
                        }
                    }
                    .foregroundStyle(tones.text)
                    .padding(.leading, leading)
                    .padding(.trailing, trailing)
                    .padding(.vertical, vertical)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// A small cover's rule, title and first author, laid out to fit `height`.
    private func smallText(width: CGFloat, height: CGFloat, titleSize: CGFloat, rule: CGFloat) -> some View {
        let tones = Self.tones(for: title)
        let titleFont = Self.font(size: titleSize, weight: .bold, condensed: true)
        let authorFont = Self.font(size: 12, weight: .medium, condensed: true)
        let ruleHeight: CGFloat = 1.5
        let gap: CGFloat = 6
        let layout = CoverText.layout(
            title: title, author: firstAuthor ?? author, width: max(0, width - 1), height: height - ruleHeight - gap,
            titleLines: 4, authorLines: 2,
            titleLineHeight: Self.lineHeight(titleFont) + Self.lineGap, authorLineHeight: Self.lineHeight(authorFont) + Self.lineGap, gap: gap,
            measureTitle: Self.measure(titleFont), measureAuthor: Self.measure(authorFont)
        )
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(tones.solid).frame(width: rule, height: ruleHeight)
                .padding(.bottom, gap)
            lines(layout.title, font: titleFont)
            Spacer(minLength: gap)
            if !layout.author.isEmpty { lines(layout.author, font: authorFont) }
        }
    }

    /// How tall one line of `font` stands.
    private static func lineHeight(_ font: NSFont) -> CGFloat {
        (font.ascender - font.descender + font.leading).rounded(.up)
    }

    private static func measure(_ font: NSFont) -> (String) -> CGFloat {
        { ($0 as NSString).size(withAttributes: [.font: font]).width }
    }

    /// Lines already measured and broken, each drawn as it was measured.
    private func lines(_ lines: [String], font: NSFont) -> some View {
        VStack(alignment: .leading, spacing: Self.lineGap) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(Font(font as CTFont)).lineLimit(1).fixedSize()
                    .frame(height: Self.lineHeight(font), alignment: .leading)
            }
        }
    }
}

/// A book in a card's picture, so a book card is the same size as every other card: the cover
/// at its true 2 by 3 shape, centred, as tall as the picture less a calm margin, with a soft
/// shadow, on the card surface like every drawn preview (a typeset cover on a quiet wash of its tone).
/// While it is being read, a thin line along the bottom edge says how far.
struct BookCardPreview: View {
    let item: SavedItem
    var showsProgress = true
    /// In a grid card: the cover itself is where the open and close flight starts and lands,
    /// as a source while the book is closed (`isSource`), so the flight keeps the 2 by 3 shape.
    var hero: Bool? = nil

    var body: some View {
        let info = item.save.book ?? Save.BookInfo()
        GeometryReader { proxy in
            let size = BookCoverFit.size(in: proxy.size)
            let shape = RoundedRectangle(cornerRadius: max(3, size.height * 0.025), style: .continuous)
            ZStack(alignment: .bottom) {
                Theme.surfaceCard
                if item.previewURL == nil {
                    TypesetCover.tones(for: item.title).tint.opacity(0.7)
                }
                BookCoverView(item: item)
                    .frame(width: size.width, height: size.height)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Theme.lineHairline))
                    .shadow(color: Shadows.floatColor, radius: 6, y: 3)
                    .heroGeometry(item.id, isSource: hero ?? true, enabled: hero != nil)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                if showsProgress, info.readingStatus == .reading, let progress = info.progress {
                    BookProgressLine(progress: progress, height: 3, rounded: false)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A book as a small picture (the List's thumbnail, a pile in Stack, a drag): the whole cover
/// on the card surface.
struct BookThumbnail: View {
    let item: SavedItem

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            ZStack {
                Theme.surfaceCard
                BookCoverView(item: item)
                    .frame(width: height * 2 / 3, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: max(2, height * 0.04), style: .continuous))
            }
            .frame(width: proxy.size.width, height: height)
        }
        .accessibilityHidden(true)
    }
}

/// How far a book is read: a thin calm line, rounded, or square along the edge of a card's
/// picture.
struct BookProgressLine: View {
    let progress: Double
    var height: CGFloat = 3
    var rounded = true

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: rounded ? height / 2 : 0).fill(Theme.lineHairline)
                RoundedRectangle(cornerRadius: rounded ? height / 2 : 0).fill(AccentTones.blue.solid)
                    .frame(width: max(rounded ? height : 0, proxy.size.width * progress))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Read")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}
