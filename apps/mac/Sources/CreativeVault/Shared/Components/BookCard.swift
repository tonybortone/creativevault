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
/// SF Pro condensed at 12 or 13 points on up to four lines of whole words (`CoverText`), and
/// the first author at 12 when there is room; below 56 points wide it shows the book icon only,
/// so no text is ever smaller than 12 points and no word is ever broken.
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

    var body: some View {
        let tones = Self.tones(for: title)
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let small = width < 120
            let spine = max(3, width * 0.035)
            let leading = small ? spine + max(6, width * 0.07) : max(10, width * 0.12)
            let trailing = small ? max(5, width * 0.06) : max(6, width * 0.08)
            let titleSize: CGFloat = width < 90 ? 12 : max(13, width * 0.1)
            ZStack(alignment: .topLeading) {
                tones.soft
                // The spine.
                Rectangle().fill(tones.solid).frame(width: spine)
                if width >= 56 {
                    VStack(alignment: .leading, spacing: small ? 6 : width * 0.05) {
                        Rectangle().fill(tones.solid).frame(width: max(12, width * 0.16), height: small ? 1.5 : 2)
                        if small {
                            lines(title, font: Self.font(size: titleSize, weight: .bold, condensed: true), maxLines: 4, width: width - leading - trailing)
                        } else {
                            Text(title)
                                .font(.system(size: titleSize, weight: .bold))
                                .tracking(-0.2)
                                .lineLimit(5)
                                // Never below 12 points.
                                .minimumScaleFactor(min(1, 12 / titleSize))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        if small, let author = firstAuthor ?? author, height >= 110 {
                            lines(author, font: Self.font(size: 12, weight: .medium, condensed: false), maxLines: 2, width: width - leading - trailing)
                        } else if !small, let author {
                            Text(author)
                                .font(.system(size: max(12, width * 0.062), weight: .medium))
                                .lineLimit(2)
                        }
                    }
                    .foregroundStyle(tones.text)
                    .padding(.leading, leading)
                    .padding(.trailing, trailing)
                    .padding(.vertical, max(9, width * 0.1))
                } else {
                    AppIconImage(.bookOpen, size: max(12, min(width, height) * 0.45))
                        .foregroundStyle(tones.text)
                        .frame(width: width, height: height)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Whole words on lines no wider than `width`, each line drawn as it was measured.
    private func lines(_ text: String, font: NSFont, maxLines: Int, width: CGFloat) -> some View {
        let measure: (String) -> CGFloat = { ($0 as NSString).size(withAttributes: [.font: font]).width }
        let lines = CoverText.lines(text, maxLines: maxLines, width: max(0, width - 1), measure: measure)
        return VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(Font(font as CTFont)).lineLimit(1).fixedSize()
            }
        }
    }
}

/// A book in a card's picture, so a book card is the same size as every other card: the cover
/// at its true 2 by 3 shape, centred, as tall as the picture less a calm margin, with a soft
/// shadow, on the artboard's plain backdrop (a typeset cover on a quiet wash of its tone).
/// While it is being read, a thin line along the bottom edge says how far.
struct BookCardPreview: View {
    let item: SavedItem
    var showsProgress = true

    var body: some View {
        let info = item.save.book ?? Save.BookInfo()
        GeometryReader { proxy in
            let size = BookCoverFit.size(in: proxy.size)
            let shape = RoundedRectangle(cornerRadius: max(3, size.height * 0.025), style: .continuous)
            ZStack(alignment: .bottom) {
                Theme.surfacePage
                if item.previewURL == nil {
                    TypesetCover.tones(for: item.title).tint.opacity(0.7)
                }
                BookCoverView(item: item)
                    .frame(width: size.width, height: size.height)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Theme.lineHairline))
                    .shadow(color: Shadows.floatColor, radius: 6, y: 3)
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
