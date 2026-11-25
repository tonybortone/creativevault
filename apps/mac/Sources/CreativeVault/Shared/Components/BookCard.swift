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
            FileImage(url: url, contentMode: contentMode) { TypesetCover(title: item.title, author: item.save.book?.authorLine) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surfaceCard)
                .clipped()
        } else {
            TypesetCover(title: item.title, author: item.save.book?.authorLine)
        }
    }
}

/// The cover of a book with no picture: an accent tone, a short rule, the title large and the
/// author at the foot, sized to the cover. Below 90 points wide it shows the book icon only, so
/// no text is ever smaller than 12 points.
struct TypesetCover: View {
    let title: String
    let author: String?

    /// One of the accent tones, the same for a title every time.
    static func tones(for title: String) -> AccentTones {
        let all: [AccentTones] = [.blue, .green, .orange, .pink, .purple, .teal, .yellow, .indigo, .red]
        let sum = title.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return all[Int(sum % UInt32(all.count))]
    }

    var body: some View {
        let tones = Self.tones(for: title)
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                tones.soft
                // The spine.
                Rectangle().fill(tones.solid).frame(width: max(3, width * 0.035))
                if width >= 90 {
                    VStack(alignment: .leading, spacing: width * 0.05) {
                        Rectangle().fill(tones.solid).frame(width: width * 0.16, height: 2)
                        Text(title)
                            .font(.system(size: max(13, width * 0.1), weight: .bold))
                            .tracking(-0.2)
                            .foregroundStyle(tones.text)
                            .lineLimit(5)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if let author {
                            Text(author)
                                .font(.system(size: max(12, width * 0.062), weight: .medium))
                                .foregroundStyle(tones.text)
                                .lineLimit(2)
                        }
                    }
                    .padding(.leading, width * 0.12)
                    .padding(.trailing, width * 0.08)
                    .padding(.vertical, width * 0.1)
                } else {
                    AppIconImage(.bookOpen, size: max(12, min(width, proxy.size.height) * 0.45))
                        .foregroundStyle(tones.text)
                        .frame(width: proxy.size.width, height: proxy.size.height)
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

/// "To read", "Reading 38%" or "Finished", on its tone.
struct BookStatusChip: View {
    let info: Save.BookInfo

    static func tones(_ status: BookStatus) -> AccentTones {
        switch status {
        case .toRead: .neutral
        case .reading: .blue
        case .finished: .green
        }
    }

    static func text(_ info: Save.BookInfo) -> String {
        let status = info.readingStatus
        guard status == .reading, let progress = info.progress else { return status.title }
        return "\(status.title) \(Int((progress * 100).rounded()))%"
    }

    var body: some View {
        let tones = Self.tones(info.readingStatus)
        Text(Self.text(info))
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(info.readingStatus == .toRead ? Theme.textSecondary : tones.text)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(info.readingStatus == .toRead ? Theme.surfaceControl : tones.tint, in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }
}

/// How far a book is read: a thin calm line.
struct BookProgressLine: View {
    let progress: Double
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.lineHairline)
                Capsule().fill(AccentTones.blue.solid).frame(width: max(height, proxy.size.width * progress))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Read")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

/// Under a book's cover in the grid: the title, the author, the status and, while it is being
/// read, how far.
struct BookCardMeta: View {
    let item: SavedItem
    var reason: SearchReason? = nil

    var body: some View {
        let info = item.save.book ?? Save.BookInfo()
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Text(info.authorLine ?? "Unknown author")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
            HStack(spacing: 6) {
                BookStatusChip(info: info)
                Spacer(minLength: 4)
                if let reason { ReasonChip(reason: reason) }
                if item.save.starred {
                    AppIconImage(.starFill, size: 13)
                        .foregroundStyle(Theme.accentYellowText)
                        .transition(.opacity)
                }
            }
            .padding(.top, 2)
            if info.readingStatus == .reading, let progress = info.progress {
                BookProgressLine(progress: progress).padding(.top, 4)
            }
        }
        .padding(.top, 11)
        .padding(.horizontal, 13)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
