import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

/// How a book reads where saves are listed: the grid card's line, the List's subtitle, the
/// search line, the cover inside a card's picture, and the ⌘K actions that find the books.
@Suite("Books: how they show")
struct BookDisplayTests {
    private func info(_ authors: [String]?, status: BookStatus? = nil, pages: Int? = nil, page: Int? = nil) -> Save.BookInfo {
        var info = Save.BookInfo(authors: authors, pages: pages, currentPage: page)
        if let status { info.readingStatus = status }
        return info
    }

    @Test("the status reads To read, Reading 27% or Finished")
    func status() {
        #expect(info(nil).statusText == "To read")
        #expect(info(nil, status: .reading).statusText == "Reading")
        #expect(info(nil, status: .reading, pages: 100, page: 27).statusText == "Reading 27%")
        #expect(info(nil, status: .finished, pages: 100, page: 27).statusText == "Finished")
    }

    @Test("a grid card says the first author, then the status, like linear.app · Link")
    func cardLine() {
        #expect(info(["James Clear"], status: .reading, pages: 100, page: 27).cardLine == "James Clear \u{00B7} Reading 27%")
        #expect(info(["Daniel Kahneman", "Amos Tversky"]).cardLine == "Daniel Kahneman \u{00B7} To read")
        #expect(info(nil, status: .finished).cardLine == "Unknown author \u{00B7} Finished")
        #expect(info([]).cardLine == "Unknown author \u{00B7} To read")
    }

    @Test("the List says the authors, then the status, never This Mac")
    func rowLine() {
        #expect(info(["James Clear"], status: .reading, pages: 100, page: 27).rowLine == "James Clear \u{00B7} Reading 27%")
        #expect(info(["David Thomas", "Andrew Hunt"]).rowLine == "David Thomas, Andrew Hunt \u{00B7} To read")
        #expect(info(["A", "B", "C", "D"]).rowLine == "A, B and 2 more \u{00B7} To read")
        #expect(info(nil).rowLine == "Unknown author \u{00B7} To read")
    }

    @Test("search says by the first two authors, then how many more")
    func byLine() {
        #expect(info(["David Thomas", "Andrew Hunt"]).byLine == "by David Thomas, Andrew Hunt")
        #expect(info(["James Clear"]).byLine == "by James Clear")
        #expect(info(["A", "B", "C"]).byLine == "by A, B and 1 more")
        #expect(info(nil).byLine == nil)
        #expect(info([]).byLine == nil)
    }

    @Test("a cover stands at 2 by 3 in the card's picture, centred, with a calm margin")
    func coverFit() {
        // A 16 by 10 picture 400 wide: 250 high.
        let size = BookCoverFit.size(in: CGSize(width: 400, height: 250))
        #expect(abs(size.width / size.height - 2.0 / 3.0) < 0.001)
        #expect(size.height < 250 && size.height >= 250 * 0.75, "the cover leaves a margin, never a sliver")
        #expect(size.height == 250 - 2 * BookCoverFit.margin(forHeight: 250))
        // The smallest card still leaves a margin.
        let small = BookCoverFit.size(in: CGSize(width: 180, height: 112.5))
        #expect(small.height <= 112.5 - 16)
        // A picture too narrow for the height fits the width instead.
        let narrow = BookCoverFit.size(in: CGSize(width: 60, height: 200))
        #expect(narrow.width <= 60)
        #expect(abs(narrow.width / narrow.height - 2.0 / 3.0) < 0.001)
        #expect(BookCoverFit.size(in: .zero) == .zero)
    }

    @Test("a small typeset cover breaks its title between words, never inside one")
    func coverLines() {
        // One unit per character, so the widths are easy to follow.
        let measure: (String) -> CGFloat = { CGFloat($0.count) }
        #expect(CoverText.lines("Thinking, Fast and Slow", maxLines: 4, width: 10, measure: measure) == ["Thinking,", "Fast and", "Slow"])
        #expect(CoverText.lines("The Pragmatic Programmer", maxLines: 4, width: 10, measure: measure) == ["The", "Pragmatic", "Programmer"])
        // A word wider than a line is cut with an ellipsis, never broken onto the next line.
        #expect(CoverText.lines("Freakonomics", maxLines: 4, width: 10, measure: measure) == ["Freakonom\u{2026}"])
        // Words left over end the last line with an ellipsis.
        #expect(CoverText.lines("Sapiens A Brief History of Humankind", maxLines: 2, width: 10, measure: measure) == ["Sapiens A", "Brief\u{2026}"])
        #expect(CoverText.lines("三体", maxLines: 4, width: 10, measure: measure) == ["三体"])
        #expect(CoverText.lines("  ", maxLines: 4, width: 10, measure: measure).isEmpty)
        // Every line fits.
        for line in CoverText.lines("Sapiens (A Brief History of Humankind)", maxLines: 4, width: 9, measure: measure) {
            #expect(measure(line) <= 9)
        }
    }

    @Test("⌘K finds the book actions by import, books, reading, kindle and highlight")
    func paletteActions() {
        #expect(PaletteAction.matching("import") == [.importHighlights])
        #expect(PaletteAction.matching("Import highlights") == [.importHighlights])
        #expect(PaletteAction.matching("books").contains(.newBook))
        #expect(PaletteAction.matching("books").contains(.reading))
        #expect(PaletteAction.matching("books").contains(.importHighlights))
        #expect(PaletteAction.matching("reading").contains(.reading))
        #expect(PaletteAction.matching("kindle") == [.importHighlights])
        #expect(PaletteAction.matching("readwise") == [.importHighlights])
        #expect(PaletteAction.matching("highlight").contains(.importHighlights))
        #expect(PaletteAction.matching("new book").first == .newBook)
        #expect(PaletteAction.matching("new").contains(.newNote))
        #expect(PaletteAction.matching("new").contains(.newBook))
        #expect(PaletteAction.matching("note") == [.newNote])
        #expect(PaletteAction.matching("notes") == [.newNote])
        #expect(PaletteAction.matching("indigo").isEmpty)
        #expect(PaletteAction.matching("   ").isEmpty)
    }

    @Test("a card's line keeps the author and the status apart, so the status is never cut")
    func lineParts() {
        let reading = info(["Steven D. Levitt", "Stephen J. Dubner"], status: .reading, pages: 100, page: 62)
        #expect(reading.firstAuthorText == "Steven D. Levitt")
        #expect(reading.authorsText == "Steven D. Levitt, Stephen J. Dubner")
        #expect(reading.cardLine == "\(reading.firstAuthorText) \u{00B7} \(reading.statusText)")
        #expect(reading.rowLine == "\(reading.authorsText) \u{00B7} \(reading.statusText)")
        #expect(info(nil).firstAuthorText == "Unknown author")
        #expect(info([]).authorsText == "Unknown author")
    }

    @Test("a CJK title with no spaces still breaks onto several lines, never before closing punctuation")
    func coverLinesCJK() {
        let measure: (String) -> CGFloat = { CGFloat($0.count) }
        #expect(CoverText.lines("三体：黑暗森林", maxLines: 4, width: 4, measure: measure) == ["三体：黑", "暗森林"])
        #expect(CoverText.lines("ノルウェイの森", maxLines: 4, width: 5, measure: measure) == ["ノルウェイ", "の森"])
        #expect(CoverText.lines("Hello 世界", maxLines: 4, width: 7, measure: measure) == ["Hello 世", "界"])
        // Latin words are still never broken.
        #expect(CoverText.lines("Freakonomics", maxLines: 4, width: 10, measure: measure) == ["Freakonom\u{2026}"])
    }

    @Test("a small typeset cover fits its title and author in its height, never past the foot")
    func coverLayout() {
        let measure: (String) -> CGFloat = { CGFloat($0.count) }
        func layout(_ title: String, _ author: String?, height: CGFloat) -> CoverText.Layout {
            CoverText.layout(title: title, author: author, width: 10, height: height,
                             titleLines: 4, authorLines: 2, titleLineHeight: 16, authorLineHeight: 15, gap: 6,
                             measureTitle: measure, measureAuthor: measure)
        }
        func used(_ result: CoverText.Layout) -> CGFloat {
            CGFloat(result.title.count) * 16 + (result.author.isEmpty ? 0 : 6 + CGFloat(result.author.count) * 15)
        }
        // Plenty of room: four title lines and both author lines.
        let roomy = layout("Sapiens A Brief History of Humankind", "Yuval Noah Harari", height: 200)
        #expect(roomy.title.count == 4)
        #expect(roomy.author == ["Yuval Noah", "Harari"])
        // The Sapiens card at Small size: the author never runs past the foot.
        for height in stride(from: CGFloat(20), through: 140, by: 1) {
            let result = layout("Sapiens A Brief History of Humankind", "Yuval Noah Harari", height: height)
            #expect(used(result) <= height, "\(result) overflows \(height)")
        }
        // Short of room, the title gives up a line so the author still shows.
        let tight = layout("Sapiens A Brief History of Humankind", "Yuval Noah Harari", height: 75)
        #expect(!tight.author.isEmpty)
        #expect(tight.title.count >= 2)
        #expect(tight.title.last?.hasSuffix("\u{2026}") == true)
        // Too short for both: the title alone, the author left out.
        let tiny = layout("Sapiens A Brief History of Humankind", "Yuval Noah Harari", height: 40)
        #expect(tiny.author.isEmpty)
        #expect(tiny.title.count == 2)
        // No author: the title takes the room.
        #expect(layout("Sapiens A Brief History of Humankind", nil, height: 70).title.count == 4)
    }

    @Test("one or two letters do not pull actions into every search")
    func paletteShortQueries() {
        #expect(PaletteAction.matching("b").isEmpty)
        #expect(PaletteAction.matching("s").isEmpty)
        #expect(PaletteAction.matching("a").isEmpty)
        #expect(PaletteAction.matching("re").isEmpty)
        #expect(PaletteAction.matching("n").isEmpty)
        // The start of an action's name still finds it.
        #expect(PaletteAction.matching("new") == [.newNote, .newBook, .newSpace])
        #expect(PaletteAction.matching("new b") == [.newBook])
        #expect(PaletteAction.matching("imp") == [.importHighlights])
        #expect(PaletteAction.matching("show r") == [.reading])
    }

    @Test("a thing named among other words still finds its action, a vague word does not")
    func paletteSubjects() {
        #expect(PaletteAction.matching("meeting notes") == [.newNote])
        #expect(PaletteAction.matching("design books").contains(.newBook))
        #expect(PaletteAction.matching("new york").isEmpty)
        #expect(PaletteAction.matching("open sans").isEmpty)
    }

    @Test("the empty ⌘K offers New note and New book first, and few enough to fit")
    func paletteSuggestions() {
        #expect(Array(PaletteAction.suggested.prefix(2)) == [.newNote, .newBook])
        #expect(PaletteAction.suggested.count <= 5)
        #expect(PaletteAction.recentLimit <= 3)
    }
}
