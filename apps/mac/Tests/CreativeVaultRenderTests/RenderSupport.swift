import AppKit
import CreativeVaultCore
@testable import CreativeVaultRender
import Foundation
import Network
import WebKit

/// Shared pieces of the WebKit render tests: one renderer whose content rules compile in a
/// temporary folder, never in the app's own store, and the fixtures.
@MainActor
enum RenderSupport {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures", isDirectory: true)
    static let sampleLibrary = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("CreativeVaultCoreTests/Fixtures/SampleLibrary/spaces", isDirectory: true)
    static let coreFixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("CreativeVaultCoreTests/Fixtures/DesignExport", isDirectory: true)

    /// One folder for this run's temporary files, removed when the test process ends.
    nonisolated static let runFolder: URL = {
        let base = ProcessInfo.processInfo.environment["CREATIVEVAULT_SUPPORT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory
        let url = base.appendingPathComponent("cv-render-run-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        atexit { try? FileManager.default.removeItem(at: RenderSupport.runFolder) }
        return url
    }()

    /// A fresh folder inside this run's folder.
    nonisolated static func tempFolder(_ name: String) throws -> URL {
        let url = runFolder.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static let rulesFolder: URL = (try? tempFolder("cv-render-rules")) ?? runFolder

    static let rules = LiveRules(store: WKContentRuleListStore(url: rulesFolder))
    static let renderer = DesignRenderer(rules: rules)

    static func fixture(_ name: String) throws -> (html: String, css: String?) {
        let folder = fixtures.appendingPathComponent(name, isDirectory: true)
        let html = try String(contentsOf: folder.appendingPathComponent("index.html"), encoding: .utf8)
        let css = try? String(contentsOf: folder.appendingPathComponent("styles.css"), encoding: .utf8)
        return (html, css)
    }

    static func input(_ name: String, width: Double = 1280, forceWidth: Double? = nil, page: Bool = false) throws -> DesignRenderInput {
        let (html, css) = try fixture(name)
        return DesignRenderInput(html: html, css: css, viewport: CGSize(width: width, height: 900), forceWidth: forceWidth, page: page, cutHeight: DesignWalker.maxCutHeight)
    }

    /// A save of the sample library, read the way the app reads it.
    static func sample(_ relativeFolder: String) throws -> SavedItem {
        let folder = sampleLibrary.appendingPathComponent(relativeFolder, isDirectory: true)
        let data = try Data(contentsOf: folder.appendingPathComponent("save.json"))
        let save = try JSONDecoder().decode(Save.self, from: data)
        let parts = relativeFolder.split(separator: "/").map(String.init)
        return SavedItem(save: save, folderURL: folder, spaceFolder: parts.first ?? "", subfolder: parts.count > 2 ? parts[1] : nil)
    }

    static func sampleInput(_ item: SavedItem) throws -> DesignRenderInput {
        guard let htmlURL = item.htmlURL else { throw DesignExportError.noCode }
        let html = try String(contentsOf: htmlURL, encoding: .utf8)
        let css = item.cssURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let shot = item.pageScreenshotURL.flatMap(ImageFiles.pixelSize)
        return DesignRenderInput.make(item: item, html: html, css: css, screenshotPixelSize: shot)
    }

    /// Runs a script over a fixture in the same locked render, for checks the walker does not
    /// report. The script must return a value.
    static func evaluate(_ input: DesignRenderInput, _ script: String) async throws -> Any? {
        try await renderer.run(input, script: script, arguments: [:])
    }

    /// Every element of a layout, depth first.
    static func elements(_ element: DesignLayout.Element) -> [DesignLayout.Element] {
        [element] + element.k.flatMap { node -> [DesignLayout.Element] in
            if case .element(let child) = node { return elements(child) }
            return []
        }
    }

    /// Every text run of a layout.
    static func runs(_ element: DesignLayout.Element) -> [DesignLayout.TextRun] {
        element.k.flatMap { node -> [DesignLayout.TextRun] in
            switch node {
            case .text(let run): [run]
            case .element(let child): runs(child)
            }
        }
    }
}

/// A server on 127.0.0.1 that answers every request with a 1 by 1 PNG and counts the
/// connections it accepts. A render with the lock in place must never reach it.
final class LoopbackServer: @unchecked Sendable {
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    private let listener: NWListener
    private let lock = NSLock()
    private var accepted = 0
    private(set) var port: UInt16 = 0

    var connections: Int { lock.withLock { accepted } }

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            self?.count()
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { _, _, _, _ in
                let head = "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: \(Self.png.count)\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + Self.png, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let started = Once()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: started.run { continuation.resume() }
                case .failed(let error): started.run { continuation.resume(throwing: error) }
                default: break
                }
            }
            listener.start(queue: .global())
        }
        port = listener.port?.rawValue ?? 0
    }

    private func count() { lock.withLock { accepted += 1 } }

    /// Connects once from this process and waits until the server counts it, so a count of
    /// zero later means something.
    func checkCounts() async throws -> Bool {
        let before = connections
        let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        connection.start(queue: .global())
        connection.send(content: Data("GET / HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".utf8), completion: .idempotent)
        defer { connection.cancel() }
        for _ in 0..<60 where connections == before {
            try await Task.sleep(for: .milliseconds(50))
        }
        return connections > before
    }

    func stop() { listener.cancel() }
}

/// Runs a block once, from any thread.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func run(_ block: () -> Void) {
        let first = lock.withLock { () -> Bool in
            defer { done = true }
            return !done
        }
        if first { block() }
    }
}

/// The first place where two JSON values differ, as a path, or nil when they are equal.
/// Numbers may differ by up to `tolerance`: another macOS rounds text metrics to other half
/// pixels (a baseline of 224 here is 224.5 on the CI's macOS).
func firstDifference(_ a: Any, _ b: Any, path: String = "$", tolerance: Double = 1) -> String? {
    if let x = a as? NSNumber, let y = b as? NSNumber, CFGetTypeID(x) != CFBooleanGetTypeID(), CFGetTypeID(y) != CFBooleanGetTypeID() {
        return abs(x.doubleValue - y.doubleValue) <= tolerance ? nil : "\(path): \(x) is not \(y)"
    }
    switch (a, b) {
    case let (x as [String: Any], y as [String: Any]):
        for key in Set(x.keys).union(y.keys).sorted() {
            guard let left = x[key], let right = y[key] else { return "\(path).\(key) is only on one side" }
            if let difference = firstDifference(left, right, path: "\(path).\(key)", tolerance: tolerance) { return difference }
        }
        return nil
    case let (x as [Any], y as [Any]):
        guard x.count == y.count else { return "\(path) has \(x.count) items, not \(y.count)" }
        for (i, (left, right)) in zip(x, y).enumerated() {
            if let difference = firstDifference(left, right, path: "\(path)[\(i)]", tolerance: tolerance) { return difference }
        }
        return nil
    case let (x as NSObject, y as NSObject):
        return x.isEqual(y) ? nil : "\(path): \(x) is not \(y)"
    default:
        return "\(path) differs"
    }
}
