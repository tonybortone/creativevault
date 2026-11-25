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

    @Test("the empty ⌘K offers New note and New book first, and few enough to fit")
    func paletteSuggestions() {
        #expect(Array(PaletteAction.suggested.prefix(2)) == [.newNote, .newBook])
        #expect(PaletteAction.suggested.count <= 5)
        #expect(PaletteAction.recentLimit <= 3)
    }
}
