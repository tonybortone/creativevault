import CreativeVaultCore
@testable import CreativeVaultRender
import Foundation
import Testing

/// The Webflow copy of real WebKit renders: the sample saves and every render fixture. With
/// `CV_WEBFLOW_DIR` set, each copy is also written there, for a person to read.
@Suite("Webflow copy of real renders", .serialized, .enabled(if: ProcessInfo.processInfo.environment["CV_SKIP_WEBKIT_TESTS"] == nil))
@MainActor
struct WebflowRenderTests {
    private func write(_ json: String, name: String) {
        guard let folder = ProcessInfo.processInfo.environment["CV_WEBFLOW_DIR"] else { return }
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? json.write(to: url.appendingPathComponent("\(name).webflow.json"), atomically: true, encoding: .utf8)
    }

    private func texts(_ node: WebflowJSON, in nodes: [String: WebflowJSON]) -> String {
        if node["text"]?.bool == true { return node["v"]?.string ?? "" }
        return (node["children"]?.array ?? []).compactMap { $0.string.flatMap { nodes[$0] } }.map { texts($0, in: nodes) }.joined()
    }

    @Test("the sample hero, pricing table and floating nav make copies that validate", .timeLimit(.minutes(1)))
    func samples() async throws {
        let paths = [
            "inspiration/2026-11-13-linear-hero-01M7A4EEC0M9S346Q3D25VT4F5",
            "clients/2026-11-12-pricing-table-01M788Y4W0SS6YS3C4DWA7N360",
            "inspiration/heroes/2026-11-13-floating-nav-01M79RDXP0V37E3S3E28JT97KB",
        ]
        for path in paths {
            let item = try RenderSupport.sample(path)
            let layout = try await RenderSupport.renderer.layout(try RenderSupport.sampleInput(item))
            let result = try WebflowXscp.make(layout, saveID: item.id, title: item.title, background: nil)
            #expect(WebflowXscp.validate(Data(result.json.utf8)) == [], "\(path)")
            #expect(!result.json.contains("url("), "\(path)")
            write(result.json, name: item.title)

            let list = WebflowJSON.decode(Data(result.json.utf8))?["payload"]?["nodes"]?.array ?? []
            let nodes = Dictionary(list.compactMap { node in node["_id"]?.string.map { ($0, node) } }, uniquingKeysWith: { a, _ in a })
            let links = list.filter { $0["type"]?.string == "Link" }
            if path.contains("linear-hero") {
                #expect(links.map { texts($0, in: nodes) } == ["Northwind", "Features", "Pricing", "Start building", "Read the method"])
                #expect(list.contains { $0["type"]?.string == "Heading" && texts($0, in: nodes) == "Plan and build products" })
                // The two buttons touch in the source, so no space goes between them.
                let actions = try #require(list.first { node in
                    (node["children"]?.array ?? []).compactMap { $0.string.flatMap { nodes[$0] } }.contains { texts($0, in: nodes) == "Start building" }
                })
                #expect(texts(actions, in: nodes) == "Start buildingRead the method")
                // Relative links were made absolute at capture; these fixtures kept them relative.
                #expect(links.allSatisfy { $0["data"]?["link"]?["url"]?.string == "#" || $0["data"]?["link"]?["url"]?.string?.hasPrefix("http") == true })
            }
        }
    }

    @Test("every render fixture makes a copy that validates", .timeLimit(.minutes(2)))
    func fixtures() async throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: RenderSupport.fixtures.path).filter { !$0.hasPrefix(".") }.sorted()
        #expect(names.count >= 10)
        for name in names {
            let page = name == "page"
            let input = try RenderSupport.input(name, width: page ? 1024 : 1280, page: page)
            let layout = try await RenderSupport.renderer.layout(input)
            let result = try WebflowXscp.make(layout, saveID: "01M7TEST0000000000000000AB", title: name, background: nil)
            #expect(WebflowXscp.validate(Data(result.json.utf8)) == [], "\(name)")
            #expect(!result.json.contains("<script") && !result.json.contains("data-"), "\(name)")
            write(result.json, name: name)
        }
    }
}
