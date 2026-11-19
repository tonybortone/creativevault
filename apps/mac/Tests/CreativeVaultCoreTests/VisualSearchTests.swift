import Foundation
import Testing
@testable import CreativeVaultCore

/// A temporary library whose saves use the pictures in `Fixtures/Visual`.
final class VisualLibrary {
    static let pictures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Visual", isDirectory: true)

    static func picture(_ name: String) -> URL { pictures.appendingPathComponent(name + ".png") }

    let temp: TempLibrary
    let store: LibraryStore
    /// This Mac's support folder for the test: the indexer's records go under it.
    var support: URL { temp.support }
    private var added = 0

    init() throws {
        temp = try TempLibrary(copyFixture: false)
        store = temp.store()
        try store.prepare()
        try store.createSpace(name: "Inspiration")
        try store.createSpace(name: "Clients")
    }

    /// Adds a save; each one is a minute newer than the one before.
    @discardableResult
    func add(
        _ title: String,
        picture: String? = nil,
        screenshot: String? = nil,
        space: String = "inspiration",
        kind: SaveKind = .section,
        domain: String = "example.com",
        colours: [Save.Colour]? = nil,
        fonts: [Save.FontInfo]? = nil,
        html: String? = nil,
        css: String? = nil
    ) throws -> SavedItem {
        added += 1
        let date = Sample.date.addingTimeInterval(Double(added) * 60)
        let save = Save(
            id: ULID.make(date: date), kind: kind, title: title,
            source: .init(url: "https://\(domain)/", domain: domain), space: space, createdAt: date,
            colours: colours, fonts: fonts
        )
        let files = SaveFilesPayload(
            preview: picture.map { FileBlob(copying: Self.picture($0), fileExtension: "png") },
            screenshot: screenshot.map { FileBlob(copying: Self.picture($0), fileExtension: "png") },
            html: html,
            css: css
        )
        return try store.write(save, files: files)
    }

    /// Reads every save and returns the index with what was found.
    func index(_ indexer: DerivedIndexer? = nil) -> (SearchIndex, LibrarySnapshot, DerivedIndexer) {
        let indexer = indexer ?? DerivedIndexer(store: store, support: support)
        let snapshot = store.load()
        indexer.update(snapshot, store: store)
        let records = indexer.all
        let index = SearchIndex(snapshot: snapshot, codeText: { [store] item in
            (store.readText(item.htmlURL) ?? "") + (store.readText(item.cssURL) ?? "")
        }, derived: { records[$0.id] })
        return (index, snapshot, indexer)
    }
}

/// Everything that runs Vision, one test at a time: Vision needs threads from the same pool
/// the tests run on, so many Vision tests blocking at once would starve it.
@Suite("Visual search", .serialized)
struct VisualSearchTests {}

// MARK: Colour

extension VisualSearchTests {
    @Suite("Colour matching")
    struct ColourMatchingTests {
        @Test("OKLab: white, black, round trip and perceptual distance")
        func oklab() throws {
            let white = try #require(OKLab(hex: "#FFFFFF"))
            let black = try #require(OKLab(hex: "000"))
            #expect(abs(white.l - 1) < 0.001 && white.chroma < 0.001)
            #expect(abs(black.l) < 0.001)
            #expect(OKLab(hex: "#5E6AD2")?.hex == "#5E6AD2")
            #expect(OKLab.canonicalHex("#abc") == "#AABBCC")
            #expect(OKLab.canonicalHex("#5e6ad2ff") == "#5E6AD2")
            #expect(OKLab(hex: "#12345") == nil)
            #expect(OKLab(hex: "decade") != nil)

            func lab(_ hex: String) -> OKLab { OKLab(hex: hex) ?? OKLab(l: -1, a: 0, b: 0) }
            let indigo = lab("#5E6AD2")
            #expect(indigo.distance(to: lab("#5E6AD3")) < 0.01)
            #expect(indigo.distance(to: lab("#6366F1")) < 0.1)
            #expect(indigo.distance(to: lab("#E5484D")) > 0.25)
            // In OKLab, two blues that look alike are closer than a blue and a grey of the same lightness.
            #expect(indigo.distance(to: lab("#4C5BD4")) < indigo.distance(to: lab("#7D7D8A")))

            #expect(ColourCloseness.percent(distance: 0) == 100)
            #expect(ColourCloseness.percent(distance: 0.008) == 96)
            #expect(ColourCloseness.percent(distance: ColourCloseness.matchDistance) == 50)
        }

        @Test("colour words: hues, neutrals, warm and cool")
        func words() throws {
            func fit(_ word: String, _ hex: String) throws -> Double {
                let colourWord = try #require(ColourWord.named(word))
                let colour = try #require(OKLab(hex: hex))
                return try #require(colourWord.fit(colour))
            }
            #expect(try fit("indigo", "#5E6AD2") > 0.5)
            #expect(try fit("Indigo", "#6366F1") > 0.5)
            #expect(try fit("indigo", "#E5484D") == 0)
            #expect(try fit("red", "#E5484D") > 0.5)
            #expect(try fit("orange", "#F76B15") > 0.5)
            #expect(try fit("blue", "#007AFF") > 0.5)
            #expect(try fit("green", "#30A46C") > 0.5)
            #expect(try fit("pink", "#EC4899") > 0.5)
            #expect(try fit("purple", "#8B5CF6") > 0.5)
            #expect(try fit("grey", "#808080") == 1)
            #expect(try fit("grey", "#5E6AD2") == 0)
            #expect(try fit("black", "#0A0A0A") == 1)
            #expect(try fit("white", "#F7F8F8") == 1)
            #expect(try fit("warm", "#F76B15") == 1)
            #expect(try fit("warm", "#007AFF") == 0)
            #expect(try fit("cool", "#007AFF") == 1)
            #expect(try fit("brown", "#8B4513") == 1)
            #expect(ColourWord.named("dark")?.fit(OKLab(l: 0.1, a: 0, b: 0)) == nil)
            #expect(ColourWord.named("zebra") == nil)
        }

        @Test("a hex code finds the closest colours first, with a colour chip")
        func hexSearch() throws {
            let library = try VisualLibrary()
            let hero = try library.add("Linear hero", picture: "hero-indigo-a", domain: "linear.app",
                                       colours: [.init(hex: "#0A0A0A", role: "text"), .init(hex: "#5E6AD2", role: "accent"), .init(hex: "#F7F8F8", role: "background")])
            let other = try library.add("Other hero", picture: "hero-indigo-c", domain: "acme.dev")
            try library.add("Dusk poster", picture: "poster-dusk", kind: .image)
            try library.add("Pricing", picture: "pricing-dark", space: "clients")
            let (index, _, _) = library.index()

            let hits = index.search("#5E6AD2")
            #expect(hits.map(\.item.id) == [hero.id, other.id])
            #expect(hits.first?.field == .colour)
            #expect(hits.first?.reason == .colour(percent: 100, hex: "#5E6AD2"))
            #expect(hits.first?.reason?.label == "colour 100%")
            // The other hero has no declared colours: its button and card colours from the picture.
            let percent = try #require(hits.last?.reason.flatMap { reason -> Int? in if case .colour(let p, _) = reason { p } else { nil } })
            #expect((70..<100).contains(percent))
            #expect(index.search("#5e6ad2").map(\.item.id) == hits.map(\.item.id))
            // Far colours match nothing.
            #expect(index.search("#00FF00").isEmpty)
            #expect(SearchText.colourQuery(" #5e6ad2 ") == "#5E6AD2")
            #expect(SearchText.colourQuery("indigo") == nil)
        }

        @Test("colour words find saves by their main colours")
        func wordSearch() throws {
            let library = try VisualLibrary()
            try library.add("Hero one", picture: "hero-indigo-a")
            try library.add("Hero two", picture: "hero-indigo-c")
            try library.add("Dusk poster", picture: "poster-dusk", kind: .image)
            try library.add("Pricing table", picture: "pricing-dark")
            try library.add("Start page", picture: "text-get-started")
            let (index, _, _) = library.index()

            #expect(index.search("dark").map(\.item.title) == ["Pricing table"])
            #expect(Set(index.search("indigo").map(\.item.title)) == ["Hero one", "Hero two"])
            #expect(index.search("warm").first?.item.title == "Dusk poster")
            #expect(index.search("orange").first?.item.title == "Dusk poster")
            #expect(Set(index.search("light").map(\.item.title)) == ["Hero one", "Hero two", "Start page"])
            #expect(index.search("dark").first?.reason?.label.hasPrefix("colour ") == true)
            // Every word must match: a colour and a word of the title.
            #expect(index.search("dark pricing").map(\.item.title) == ["Pricing table"])
            #expect(index.search("indigo pricing").isEmpty)
        }

        @Test("colours from the CSS count too, before and after the pictures are read")
        func cssColours() throws {
            let colours = StyleSheetReader.colours(in: """
            .a { color: #5E6AD2; background: rgb(247 248 248); }
            .b { border-color: #5e6ad2; box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.02); }
            #hero { fill: hsl(0, 0%, 100%); }
            """)
            #expect(colours.first?.hex == "#5E6AD2")
            #expect(colours.first?.count == 2)
            #expect(colours.contains { $0.hex == "#F7F8F8" })
            #expect(colours.contains { $0.hex == "#FFFFFF" })
            // The shadow is nearly transparent; the selector #hero is not a colour.
            #expect(!colours.contains { $0.hex == "#000000" })
            #expect(colours.count == 3)

            let library = try VisualLibrary()
            let item = try library.add("Coded", html: "<div style=\"color: #F76B15\">Hi</div>", css: ".x { background: #5E6AD2 }")
            let (index, _, _) = library.index()
            #expect(index.search("#F76B15").map(\.item.id) == [item.id])
            #expect(index.search("#5E6AD2").map(\.item.id) == [item.id])
        }
    }
}

// MARK: Fonts

extension VisualSearchTests {
    @Suite("Font matching")
    struct FontMatchingTests {
        @Test("family names are cleaned the way pages write them")
        func clean() {
            for raw in ["\"Inter\"", "'Inter Variable'", "__Inter_d65c78", "__Inter_Fallback_d65c78", "InterVariable", " Inter "] {
                #expect(FontName.clean(raw) == "Inter", "\(raw)")
            }
            #expect(FontName.clean("__Instrument_Serif_a1b2c3") == "Instrument Serif")
            #expect(FontName.clean("sans-serif") == nil)
            #expect(FontName.clean("-apple-system") == nil)
            #expect(FontName.clean("var(--font)") == nil)
            #expect(FontName.primary(inStack: "var(--x), -apple-system, 'Söhne', sans-serif") == "Söhne")
            #expect(FontName.key("Söhne Breit") == "sohne breit")
            #expect(FontName.weight("600") == 600)
            #expect(FontName.weight("SemiBold") == 600)
            #expect(FontName.weight("bold") == 700)
            #expect(FontName.weight("16") == nil)
        }

        @Test("fonts and weights from the CSS: families, shorthand, variables and @font-face")
        func fromCSS() {
            let fonts = StyleSheetReader.fonts(in: """
            :root { --font-display: "Instrument Serif", serif; }
            .a { font-family: "Inter", -apple-system, sans-serif; font-weight: 600; }
            .b { font: 400 16px/1.5 Inter, sans-serif; }
            .c p { font-family: Inter; }
            h1 { font-family: var(--font-display); font-weight: bold; }
            @font-face { font-family: "Geist"; font-weight: 100 900; src: url(geist.woff2); }
            /* .d { font-family: Comic Sans MS } */
            """)
            #expect(fonts.first?.family == "Inter")
            #expect(fonts.first?.weights == [400, 600])
            #expect(fonts.contains(DerivedFont(family: "Instrument Serif", weights: [700])))
            #expect(fonts.contains(DerivedFont(family: "Geist", weights: [100, 900])))
            #expect(!fonts.contains { $0.family.contains("Comic") })
        }

        @Test("a font name or weight finds the saves using it, with a font chip")
        func search() throws {
            let library = try VisualLibrary()
            let inter = try library.add("Linear hero", fonts: [.init(family: "Inter", weights: [600, 400])])
            let serif = try library.add("Editorial", css: "h1 { font-family: 'Instrument Serif', serif; font-weight: 400 }")
            let sohne = try library.add("Stripe docs", fonts: [.init(family: "Söhne", weights: [500])])
            try library.add("No fonts here")
            let (index, _, _) = library.index()

            let hits = index.search("Inter")
            #expect(hits.map(\.item.id) == [inter.id])
            #expect(hits.first?.field == .font)
            #expect(hits.first?.reason?.label == "font Inter 600")
            #expect(index.search("inter 400").first?.reason?.label == "font Inter 400")
            #expect(index.search("int").map(\.item.id) == [inter.id])
            #expect(index.search("semibold").map(\.item.id) == [inter.id])
            #expect(index.search("instrument serif").map(\.item.id) == [serif.id])
            #expect(index.search("instrument serif").first?.reason?.label == "font Instrument Serif 400")
            #expect(index.search("sohne").map(\.item.id) == [sohne.id])
            #expect(index.search("Söhne").first?.reason?.label == "font Söhne 500")
            #expect(index.search("Helvetica").isEmpty)
            // A title still beats a font.
            let notes = try library.add("Interview notes")
            let (again, _, _) = library.index()
            #expect(again.search("inter").map(\.item.id) == [notes.id, inter.id])
        }
    }
}

// MARK: Text in pictures

extension VisualSearchTests {
    @Suite("Text in images")
    struct TextInImageTests {
        @Test("Vision reads the words in a fixture picture")
        func reads() throws {
            let image = try #require(ImageFeatures.imageForText(at: VisualLibrary.picture("text-get-started")))
            let text = try ImageFeatures.recognisedText(in: image)
            #expect(text.contains("Get started free"))
            #expect(text.lowercased().contains("credit card"))
            let pricing = try ImageFeatures.recognisedText(in: try #require(ImageFeatures.imageForText(at: VisualLibrary.picture("pricing-dark"))))
            #expect(pricing.contains("Simple pricing"))
        }

        @Test("text in the preview and the screenshot is indexed and found, with a chip")
        func indexed() throws {
            let library = try VisualLibrary()
            let landing = try library.add("Landing", picture: "text-get-started", screenshot: "pricing-dark", domain: "acme.dev")
            try library.add("Hero", picture: "hero-indigo-a")
            let (index, _, indexer) = library.index()

            let record = try #require(indexer.record(id: landing.id))
            #expect(record.text.contains("Get started free"))
            #expect(record.text.contains("Simple pricing"))

            let hits = index.search("started free")
            #expect(hits.map(\.item.id) == [landing.id])
            #expect(hits.first?.field == .text)
            #expect(hits.first?.reason == .textInImage)
            #expect(hits.first?.reason?.label == "text in image")
            #expect(index.search("credit card").map(\.item.id) == [landing.id])
            #expect(index.search("Simple pricing").map(\.item.id) == [landing.id])
            // The hero's heading is a picture too.
            #expect(index.search("plan and build").map(\.item.title) == ["Hero"])
            // Titles still rank above words in pictures, and say nothing more.
            #expect(index.search("landing").first?.field == .title)
            #expect(index.search("landing").first?.reason == nil)
            // A title word and a word in the picture: the chip says where the rest was found.
            let mixed = index.search("landing credit")
            #expect(mixed.map(\.item.id) == [landing.id])
            #expect(mixed.first?.field == .title)
            #expect(mixed.first?.reason == .textInImage)
        }

        @Test("the existing text search works the same once the sample library is indexed")
        func existingSearch() throws {
            let library = try TempLibrary()
            let store = library.store()
            let snapshot = store.load()
            let indexer = DerivedIndexer(store: store, support: library.support)
            indexer.update(snapshot, store: store)
            let records = indexer.all
            #expect(records.count == snapshot.items.count)
            let index = SearchIndex(snapshot: snapshot, codeText: { (store.readText($0.htmlURL) ?? "") + (store.readText($0.cssURL) ?? "") }, derived: { records[$0.id] })
            #expect(index.search("linear").first?.item.title == "Linear hero")
            #expect(index.search("linear").first?.field == .title)
            #expect(index.search("hero__title").map(\.item.title) == ["Linear hero"])
            #expect(index.search("button easing").map(\.item.title) == ["Linear hero"])
            #expect(index.search("type studies").map(\.item.title) == ["Geist"])
            #expect(index.search("LINEAR hero").map(\.item.title) == ["Linear hero", "Floating nav"])
            #expect(index.search("linear zebra").isEmpty)
            #expect(index.search("vercel", space: "clients").map(\.item.title) == ["Pricing table"])
            // And the sample's declared colours are found by hex.
            #expect(index.search("#5E6AD2").first?.item.title == "Linear hero")
        }
    }
}

// MARK: Similarity

extension VisualSearchTests {
    @Suite("Similarity")
    struct SimilarityTests {
        @Test("the stored feature print distance is Vision's own")
        func sameAsVision() throws {
            let a = try #require(ImageFeatures.image(at: VisualLibrary.picture("hero-indigo-a"), maxPixel: 512))
            let b = try #require(ImageFeatures.image(at: VisualLibrary.picture("poster-dusk"), maxPixel: 512))
            let printA = try #require(try ImageFeatures.featurePrint(of: a))
            let printB = try #require(try ImageFeatures.featurePrint(of: b))
            let ours = try #require(printA.distance(to: printB))
            #expect(abs(ours - (try ImageFeatures.visionDistance(a, b))) < 0.001)
            #expect(printA.distance(to: printA) == 0)

            // Round trip through JSON, bit for bit.
            let decoded = try JSONDecoder().decode(FeaturePrint.self, from: JSONEncoder().encode(printA))
            #expect(decoded == printA)
            #expect(printA.distance(to: FeaturePrint(revision: printA.revision + 1, values: printA.values)) == nil)
        }

        @Test("More like this: the closest look first, from any site and space")
        func lookalikes() throws {
            let library = try VisualLibrary()
            let a = try library.add("Hero A", picture: "hero-indigo-a", domain: "linear.app")
            let b = try library.add("Hero B", picture: "hero-indigo-b", space: "clients", domain: "acme.dev")
            let c = try library.add("Hero C", picture: "hero-indigo-c", domain: "other.io")
            try library.add("Pricing", picture: "pricing-dark", domain: "vercel.com")
            try library.add("Dusk", picture: "poster-dusk", kind: .image)
            try library.add("Words", picture: "text-get-started")
            let (index, _, indexer) = library.index()

            let hits = index.lookalikes(of: a.id)
            #expect(Array(hits.prefix(2).map(\.item.id)) == [b.id, c.id])
            #expect(hits.first?.reason?.label == "nearly the same")
            #expect(!hits.contains { $0.item.id == a.id })
            // Strictly ordered by distance.
            let records = indexer.all
            let printA = try #require(records[a.id]?.featurePrint)
            let distances = hits.compactMap { records[$0.item.id]?.featurePrint.flatMap(printA.distance) }
            #expect(distances == distances.sorted())
            #expect(distances.allSatisfy { $0 < printA.unrelatedDistance })
            #expect(index.lookalikes(of: a.id, limit: 1).map(\.item.id) == [b.id])
            #expect(index.lookalikes(of: "missing").isEmpty)
        }

        @Test("ordering by distance with known prints")
        func knownPrints() {
            func item(_ n: Int) -> SavedItem {
                let save = Save(id: "S\(n)", kind: .section, title: "Save \(n)", source: .init(url: "https://e.com", domain: "e.com"),
                                space: "s", createdAt: Date(timeIntervalSince1970: Double(n)))
                return SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/s/\(n)"), spaceFolder: "s")
            }
            func unit(_ angle: Float) -> FeaturePrint { FeaturePrint(revision: 2, values: [cos(angle), sin(angle), 0]) }
            let items = (0..<5).map(item)
            // Angles from save 0: 0.5, 0.1, 0.9 and 0.3 radians; distance grows with the angle.
            let prints: [String: FeaturePrint] = ["S0": unit(0), "S1": unit(0.5), "S2": unit(0.1), "S3": unit(0.9), "S4": unit(0.3)]
            let index = SearchIndex(snapshot: LibrarySnapshot(items: items), derived: { item in prints[item.id].map { DerivedRecord(id: item.id, stamp: "", featurePrint: $0) } })
            #expect(index.lookalikes(of: "S0").map(\.item.id) == ["S2", "S4", "S1", "S3"])
            #expect(index.lookalikes(of: "S3").map(\.item.id) == ["S1", "S4", "S2", "S0"])
        }
    }
}

// MARK: Duplicates

extension VisualSearchTests {
    @Suite("Duplicate guard")
    struct DuplicateGuardTests {
        @Test("a nearly identical save in the same space is caught, not one in another space")
        func near() throws {
            let library = try VisualLibrary()
            let original = try library.add("Hero", picture: "hero-indigo-a")
            let layout = try library.add("Other layout", picture: "hero-indigo-c")
            let again = try library.add("Hero again", picture: "hero-indigo-b")
            let elsewhere = try library.add("Hero for a client", picture: "hero-indigo-b", space: "clients")
            let (_, snapshot, indexer) = library.index()
            let records = indexer.all

            let match = try #require(DuplicateGuard.match(for: snapshot.item(id: again.id)!, among: snapshot.items, records: records))
            #expect(match.existingID == original.id)
            #expect(!match.exact)
            #expect((match.distance ?? 1) < 0.25)
            #expect(DuplicateGuard.match(for: snapshot.item(id: layout.id)!, among: snapshot.items, records: records) == nil)
            #expect(DuplicateGuard.match(for: snapshot.item(id: elsewhere.id)!, among: snapshot.items, records: records) == nil)
            // The first one is never a copy of a later one.
            #expect(DuplicateGuard.match(for: snapshot.item(id: original.id)!, among: snapshot.items, records: records) == nil)
        }

        @Test("the same code is an exact copy")
        func exact() throws {
            let library = try VisualLibrary()
            let first = try library.add("Card", html: "<div class=card>Hi</div>", css: ".card{color:#111}")
            try library.add("Different", html: "<div>Other</div>", css: ".x{color:#222}")
            let second = try library.add("Card again", html: "<div class=card>Hi</div>", css: ".card{color:#111}")
            let (_, snapshot, indexer) = library.index()
            let match = try #require(DuplicateGuard.match(for: snapshot.item(id: second.id)!, among: snapshot.items, records: indexer.all))
            #expect(match.existingID == first.id)
            #expect(match.exact)
        }
    }
}

// MARK: Derived index

extension VisualSearchTests {
    @Suite("Derived index")
    struct DerivedIndexTests {
        @Test("records live in this Mac's cache folder and only changed saves are read again")
        func incremental() throws {
            let library = try VisualLibrary()
            let hero = try library.add("Hero", picture: "hero-indigo-a")
            try library.add("Poster", picture: "poster-dusk", kind: .image)
            try library.add("Pricing", picture: "pricing-dark", fonts: [.init(family: "Inter")])
            let store = library.store
            let folder = AppPaths.libraryCacheDirectory(for: store.root, in: library.support).appendingPathComponent("derived")

            let first = DerivedIndexer(store: store, support: library.support)
            var batches: [DerivedIndexer.Progress] = []
            let progress = first.update(store.load(), store: store, onBatch: { _, progress in batches.append(progress) })
            // Two steps per save: how it looks, then the text in its pictures.
            #expect(progress == .init(done: 6, total: 6))
            #expect(batches.last == .init(done: 6, total: 6))
            #expect(first.all.values.allSatisfy { $0.textRead })
            #expect(first.computedCount == 3)
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(hero.id).json").path))

            // A new launch loads the records from disk and reads nothing.
            let second = DerivedIndexer(store: store, support: library.support)
            #expect(second.update(store.load(), store: store).total == 0)
            #expect(second.computedCount == 0)
            #expect(second.all.count == 3)

            // A changed picture is read again, and only that save.
            let preview = hero.folderURL.appendingPathComponent("preview.png")
            try FileManager.default.removeItem(at: preview)
            try FileManager.default.copyItem(at: VisualLibrary.picture("poster-dusk"), to: preview)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(120)], ofItemAtPath: preview.path)
            #expect(second.update(store.load(), store: store).total == 2)
            #expect(second.computedCount == 1)
            #expect(second.record(id: hero.id)?.colours.contains { $0.source == .image && $0.hex.hasPrefix("#F") } == true)

            // The folder is only a cache: deleted, everything is read again.
            try FileManager.default.removeItem(at: folder)
            let third = DerivedIndexer(store: store, support: library.support)
            #expect(third.update(store.load(), store: store).total == 6)
        }

        @Test("every save is looked at before any text is read, and text arrives in a second pass")
        func lookFirstThenText() throws {
            let library = try VisualLibrary()
            try library.add("One", picture: "text-get-started")
            try library.add("Two", picture: "pricing-dark")
            let store = library.store
            let indexer = DerivedIndexer(store: store, support: library.support)
            var seen: [(id: String, textRead: Bool)] = []
            indexer.update(store.load(), store: store, batchSize: 1, onBatch: { records, _ in
                seen += records.map { ($0.id, $0.textRead) }
            })
            // Both looks come before either text.
            #expect(seen.map(\.textRead) == [false, false, true, true])
            #expect(indexer.all.values.allSatisfy { $0.textRead && $0.featurePrint != nil })
            // Stopped after the looks, the next run only reads the text.
            let fresh = try VisualLibrary()
            try fresh.add("Three", picture: "text-get-started")
            let other = DerivedIndexer(store: fresh.store, support: fresh.support)
            var steps = 0
            other.update(fresh.store.load(), store: fresh.store, batchSize: 1, isCancelled: { steps >= 1 }, onBatch: { records, _ in steps += records.count })
            #expect(other.all.values.first?.textRead == false)
            let rest = DerivedIndexer(store: fresh.store, support: fresh.support).update(fresh.store.load(), store: fresh.store)
            #expect(rest.total == 1)
        }

        @Test("records of saves that are gone are removed")
        func prune() throws {
            let library = try VisualLibrary()
            let keep = try library.add("Keep", picture: "hero-indigo-a")
            let gone = try library.add("Gone", picture: "poster-dusk")
            let store = library.store
            let indexer = DerivedIndexer(store: store, support: library.support)
            indexer.update(store.load(), store: store)
            try store.trash(gone)
            indexer.update(store.load(), store: store)
            #expect(indexer.record(id: gone.id) == nil)
            #expect(indexer.record(id: keep.id) != nil)
            #expect(!FileManager.default.fileExists(atPath: indexer.folder.appendingPathComponent("\(gone.id).json").path))
        }

        @Test("a cancelled run stops and keeps what is done; the next run finishes")
        func cancelled() async throws {
            let library = try VisualLibrary()
            try library.add("One", picture: "hero-indigo-a")
            try library.add("Two", picture: "poster-dusk")
            let store = library.store
            let indexer = DerivedIndexer(store: store, support: library.support)
            let snapshot = store.load()
            let stopped = await Task.detached(priority: .utility) {
                withUnsafeCurrentTask { $0?.cancel() }
                return indexer.update(snapshot, store: store)
            }.value
            #expect(stopped.done == 0)
            #expect(indexer.computedCount == 0)
            #expect(indexer.update(snapshot, store: store).done == 4)
        }

        @Test("an index refreshes in place as records arrive")
        func refresh() throws {
            let library = try VisualLibrary()
            let poster = try library.add("Poster", picture: "poster-dusk", kind: .image)
            let snapshot = library.store.load()
            let before = SearchIndex(snapshot: snapshot)
            #expect(before.search("warm").isEmpty)
            #expect(before.lookedAtCount == 0)
            let indexer = DerivedIndexer(store: library.store, support: library.support)
            indexer.update(snapshot, store: library.store)
            let after = before.updating(Array(indexer.all.values))
            #expect(after.search("warm").map(\.item.id) == [poster.id])
            #expect(after.lookedAtCount == 1)
            #expect(after.hasLooked(at: poster.id))
            #expect(after.colours(of: poster.id).first == "#FA7D41")
        }

        @Test("search stays quick with thousands of saves")
        func thousands() {
            var items: [SavedItem] = []
            var records: [String: DerivedRecord] = [:]
            var generator = SystemRandomNumberGenerator()
            let palette = ["#5E6AD2", "#0A0A0A", "#F7F8F8", "#F76B15", "#30A46C", "#E5484D", "#007AFF", "#FFD27A"]
            for n in 0..<4000 {
                let id = "S\(n)"
                let save = Save(id: id, kind: .section, title: "Save number \(n)", source: .init(url: "https://site\(n % 90).com", domain: "site\(n % 90).com"),
                                space: "s", createdAt: Date(timeIntervalSince1970: Double(n)), fonts: [.init(family: n % 3 == 0 ? "Inter" : "Geist", weights: [400, 600])])
                items.append(SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/s/\(n)"), spaceFolder: "s"))
                let values = (0..<768).map { _ in Float.random(in: -1...1, using: &generator) }
                records[id] = DerivedRecord(
                    id: id, stamp: "",
                    colours: (0..<5).map { DerivedColour(hex: palette[($0 + n) % palette.count], source: .image, coverage: $0 == 0 ? 0.6 : 0.1) },
                    text: "Get started free pricing for teams \(n)",
                    featurePrint: FeaturePrint(revision: 2, values: values)
                )
            }
            let clock = ContinuousClock()
            let elapsed = clock.measure {
                let index = SearchIndex(snapshot: LibrarySnapshot(items: items), derived: { records[$0.id] })
                #expect(index.search("#5E6AD2", limit: 50).count == 50)
                #expect(!index.search("dark").isEmpty)
                #expect(index.search("inter 600").count == 50)
                #expect(!index.search("started").isEmpty)
                #expect(index.lookalikes(of: "S10").count <= 8)
            }
            #expect(elapsed < .seconds(3))
        }
    }
}
