import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("App icons")
struct AppIconTests {
    /// apps/mac, from this file.
    private var mac: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test("every icon has path data that draws inside Phosphor's 256 grid")
    func pathData() {
        #expect(!AppIcon.allCases.isEmpty)
        for icon in AppIcon.allCases {
            #expect(!icon.pathData.isEmpty, "\(icon)")
            let box = icon.cgPath.boundingBoxOfPath
            #expect(!box.isNull && box.width > 8 && box.height > 8, "\(icon) draws nothing")
            #expect(box.minX >= -1 && box.minY >= -1 && box.maxX <= AppIcon.gridSize + 1 && box.maxY <= AppIcon.gridSize + 1, "\(icon) leaves the grid: \(box)")
        }
        #expect(Set(AppIcon.allCases.map(\.rawValue)).count == AppIcon.allCases.count)
    }

    @Test("Phosphor's licence ships next to the vendored icons")
    func licence() throws {
        let text = try String(contentsOf: mac.appendingPathComponent("ThirdParty/phosphor/LICENSE"), encoding: .utf8)
        #expect(text.contains("MIT License"))
        #expect(text.contains("Phosphor Icons"))
    }

    @Test("no view draws an SF Symbol outside a menu")
    func noSymbolsInViews() throws {
        let sources = mac.appendingPathComponent("Sources/CreativeVault")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        #expect(files.count > 20)
        var found: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            found += Self.symbolsOutsideMenus(in: text).map { "\(file.lastPathComponent):\($0)" }
        }
        #expect(found.isEmpty, "Draw these with AppIconImage or AppLabel: \(found.joined(separator: ", "))")
    }

    @Test("the scan sees symbols in views and lets menus keep theirs")
    func scanItself() {
        let view = """
        struct A: View {
            var body: some View {
                Button { go() } label: { Label("Go", systemImage: "arrow.up") }
                Image(systemName: "star")
            }
        }
        """
        #expect(Self.symbolsOutsideMenus(in: view) == [3, 4])
        let menu = """
        struct B: View {
            var body: some View {
                Text("Hi").contextMenu {
                    Button { go() } label: { Label("Go", systemImage: "arrow.up") }
                }
                Menu("More") {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                // Image(systemName: "star") in a comment is fine.
            }
        }
        """
        #expect(Self.symbolsOutsideMenus(in: menu).isEmpty)
    }

    /// Line numbers of `Image(systemName:` and `systemImage:` that are not inside a menu
    /// (`.contextMenu`, `Menu`, `CommandMenu`, `CommandGroup`, a `…MenuItems` view), found by
    /// following the braces. Strings and line comments are skipped.
    static func symbolsOutsideMenus(in source: String) -> [Int] {
        let menu = try! Regex(#"contextMenu|\bMenu\b|CommandMenu|CommandGroup|MenuItems"#)
        var openers: [String] = []
        var lines: [Int] = []
        for (index, raw) in source.components(separatedBy: "\n").enumerated() {
            // Drop string contents and a trailing line comment, so braces in them do not count.
            var code = raw.replacing(try! Regex(#""(?:\\.|[^"\\])*""#), with: "\"\"")
            if let comment = code.range(of: "//") { code = String(code[..<comment.lowerBound]) }
            if code.contains("Image(systemName:") || code.contains("systemImage:") {
                let inMenu = openers.contains { $0.contains(menu) } || code.contains(menu)
                if !inMenu { lines.append(index + 1) }
            }
            for character in code {
                if character == "{" { openers.append(code) } else if character == "}", !openers.isEmpty { openers.removeLast() }
            }
        }
        return lines
    }
}
