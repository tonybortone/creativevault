import Foundation

/// One change to a book's highlights, said by the highlight it is about, never by its place in
/// a list read earlier. The store applies it to `highlights.md` as the file is now, so a
/// highlight another Mac added or moved in the meantime is never lost or written over.
public enum HighlightEdit: Sendable, Hashable {
    /// At the end.
    case add(Highlight)
    /// At a place, for the undo of a delete.
    case insert(Highlight, at: Int)
    /// The highlight in place of the old one, where that one is now. When the old one is gone
    /// (deleted on another Mac), the new one is added at the end, so typed words stay.
    case replace(Highlight, with: Highlight)
    /// Removes the highlight; nothing happens when it is already gone.
    case delete(Highlight)
    /// One place up or down.
    case move(Highlight, up: Bool)
    case sortByPage
    /// The highlights in this order; any not named keep their order after them.
    case arrange([Highlight])
    /// An import: only what is new is added, a note made later joins its highlight, and a
    /// passage made longer takes the place of the shorter one (`HighlightMerge`).
    case merge([Highlight])

    public func apply(to list: [Highlight]) -> [Highlight] {
        var result = list
        switch self {
        case .add(let highlight):
            result.append(highlight)
        case .insert(let highlight, let index):
            result.insert(highlight, at: min(max(0, index), result.count))
        case .replace(let old, let new):
            if let index = Self.index(of: old, in: result) { result[index] = new } else { result.append(new) }
        case .delete(let highlight):
            if let index = Self.index(of: highlight, in: result) { result.remove(at: index) }
        case .move(let highlight, let up):
            guard let index = Self.index(of: highlight, in: result) else { break }
            let target = up ? index - 1 : index + 1
            if result.indices.contains(target) { result.swapAt(index, target) }
        case .sortByPage:
            result = HighlightsMarkdown.sortedByPage(result)
        case .arrange(let order):
            var rest = result
            var arranged: [Highlight] = []
            for highlight in order {
                if let index = rest.firstIndex(of: highlight) ?? rest.firstIndex(where: { $0.dedupeKey == highlight.dedupeKey }) {
                    arranged.append(rest.remove(at: index))
                }
            }
            result = arranged + rest
        case .merge(let incoming):
            result = HighlightMerge.merge(incoming, into: list).highlights
        }
        return result
    }

    /// The change that puts `before` back, applied to `after` (or to the file as it is then).
    /// A merge has no undo of its own; it returns the order of `before`.
    public func inverse(before: [Highlight], after: [Highlight]) -> HighlightEdit {
        switch self {
        case .add(let highlight), .insert(let highlight, _):
            return .delete(highlight)
        case .delete(let highlight):
            guard let index = Self.index(of: highlight, in: before) else { return .arrange(before) }
            return .insert(before[index], at: index)
        case .replace(let old, let new):
            guard let index = Self.index(of: old, in: before) else { return .delete(new) }
            return .replace(new, with: before[index])
        case .move, .sortByPage, .arrange, .merge:
            return .arrange(before)
        }
    }

    /// The highlight in a list: the same one exactly, else the same passage (its note or place
    /// changed on another Mac). The last such, so an undo of an add takes away the one added.
    static func index(of highlight: Highlight, in list: [Highlight]) -> Int? {
        if let exact = list.lastIndex(of: highlight) { return exact }
        let key = highlight.dedupeKey
        return list.lastIndex { $0.dedupeKey == key }
    }
}

/// A book's highlights with others added in: what an import does, and what two Macs' copies of
/// `highlights.md` become. Each passage is normalised once, so thousands stay quick.
public struct HighlightMerge: Sendable {
    /// The highlights there were, then the new ones.
    public var highlights: [Highlight]
    /// Where the ones not there yet are in `highlights`.
    var addedIndices: [Int] = []
    /// Highlights already there that took a note made later, or a longer passage.
    var updatedIndices: Set<Int> = []
    /// Highlights coming in that were already there as they are.
    public var alreadyThere = 0
    let existingCount: Int

    init(highlights: [Highlight]) {
        self.highlights = highlights
        existingCount = highlights.count
    }

    /// The ones not there yet, as they are written.
    public var added: [Highlight] { addedIndices.map { highlights[$0] } }
    /// How many highlights already there changed.
    public var updated: Int { updatedIndices.count }

    public var changed: Bool { !addedIndices.isEmpty || !updatedIndices.isEmpty }

    /// A highlight already there took something new; one added by this merge stays added.
    private mutating func touched(_ index: Int) {
        if index < existingCount { updatedIndices.insert(index) }
    }

    public static func merge(_ incoming: [Highlight], into existing: [Highlight]) -> HighlightMerge {
        var merge = HighlightMerge(highlights: existing)
        var byKey: [String: Int] = [:]
        var byStart: [Int: [Int]] = [:]
        var words: [String] = []
        func register(_ index: Int) {
            let highlight = merge.highlights[index]
            let key = highlight.dedupeKey
            if byKey[key] == nil { byKey[key] = index }
            if index == words.count { words.append(Highlight.normalised(highlight.text)) } else { words[index] = Highlight.normalised(highlight.text) }
            if !highlight.text.isEmpty, let start = Highlight.leadingNumber(highlight.location) { byStart[start, default: []].append(index) }
        }
        for index in merge.highlights.indices { register(index) }

        for highlight in incoming {
            if let index = byKey[highlight.dedupeKey] {
                if let note = joined(merge.highlights[index].note, highlight.note) {
                    merge.highlights[index].note = note
                    merge.touched(index)
                } else {
                    merge.alreadyThere += 1
                }
                continue
            }
            if !highlight.text.isEmpty, let start = Highlight.leadingNumber(highlight.location), let near = byStart[start] {
                let mine = Highlight.normalised(highlight.text)
                if let index = near.first(where: { words[$0].contains(mine) || mine.contains(words[$0]) }) {
                    if mine.count > words[index].count {
                        // Made longer on the Kindle: the longer passage, with the notes of both,
                        // keeping the day it was first added.
                        let old = merge.highlights[index]
                        var longer = highlight
                        longer.note = joined(old.note, highlight.note) ?? old.note
                        longer.added = old.added ?? highlight.added
                        longer.page = highlight.page ?? old.page
                        merge.highlights[index] = longer
                        words[index] = mine
                        byKey[longer.dedupeKey] = index
                        merge.touched(index)
                    } else if let note = joined(merge.highlights[index].note, highlight.note) {
                        merge.highlights[index].note = note
                        merge.touched(index)
                    } else {
                        merge.alreadyThere += 1
                    }
                    continue
                }
            }
            merge.highlights.append(highlight)
            merge.addedIndices.append(merge.highlights.count - 1)
            register(merge.highlights.count - 1)
        }
        return merge
    }

    /// The note with a new one joined to it, or nil when the new one adds nothing (none, or
    /// the same words already there, whatever the punctuation).
    static func joined(_ old: String?, _ new: String?) -> String? {
        guard let new = new?.trimmingCharacters(in: .whitespacesAndNewlines), !new.isEmpty else { return nil }
        guard let old, !old.isEmpty else { return new }
        let key = HighlightImport.titleKey(new)
        if HighlightImport.titleKey(old).contains(key) { return nil }
        return old + "\n" + new
    }
}

/// The title and details of a book, as the book page edits them.
public struct BookFields: Hashable, Sendable {
    public var title: String
    public var info: Save.BookInfo

    public init(title: String, info: Save.BookInfo) {
        self.title = title
        self.info = info
    }

    public init(_ item: SavedItem) {
        self.init(title: item.title, info: item.save.book ?? Save.BookInfo())
    }

    /// What the page writes: each field the person changed since `base`, and every other field
    /// as `theirs` holds it now (changed on another Mac). Fields this app does not know are
    /// kept as `theirs` has them.
    public static func merged(base: BookFields, mine: BookFields, theirs: BookFields) -> BookFields {
        var result = theirs
        if mine.title != base.title { result.title = mine.title }
        func take<Value: Equatable>(_ path: WritableKeyPath<Save.BookInfo, Value>) {
            if mine.info[keyPath: path] != base.info[keyPath: path] { result.info[keyPath: path] = mine.info[keyPath: path] }
        }
        take(\.authors)
        take(\.status)
        take(\.startedOn)
        take(\.finishedOn)
        take(\.pages)
        take(\.currentPage)
        take(\.percent)
        take(\.isbn)
        take(\.openLibrary)
        take(\.year)
        return result
    }
}

/// Whether a book's highlights can be changed on this Mac now.
public enum HighlightsAvailability: Equatable, Sendable {
    case ready
    /// `highlights.md` is in iCloud or Dropbox and not here yet; it is asked for.
    case notOnThisMac
    /// Larger than a book holds (5 MB), as another app can write it; it is never cut short.
    case tooLong
}

/// A change written: the book as it is now, and its highlights before and after.
public struct HighlightChange: Sendable {
    public var item: SavedItem
    public var before: [Highlight]
    public var after: [Highlight]
}
