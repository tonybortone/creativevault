import Darwin
import Foundation

/// The exports a warm job made ahead of time, one folder per save in Application Support
/// (`DesignExport/<save id>/`, `CREATIVEVAULT_SUPPORT_DIR` in debug builds), never in the
/// library. The library folder stays the truth: this is a cache, safe to delete.
///
/// A folder holds the drag file (the layers `.svg` or the save's picture as one, the cleaned
/// SVG of an icon or SVG image, the swatches `.svg`, or a copy of an image's original named
/// after the save), the Webflow copy when there is one, and `manifest.json`. The manifest's fingerprint names the files the
/// export read, by size and date: when one changes, the entry is stale and is never used.
///
/// Every file is written under a temporary name and then renamed, so a drag never sees half a
/// file. The 60 folders used last stay, within 300 MB.
public struct DesignExportCache: Sendable {
    /// Goes up when the output changes, so older entries are made again.
    public static let generator = 3
    static let manifestName = "manifest.json"
    static let webflowName = "webflow.json"

    public let folder: URL
    /// How many folders stay.
    public let keep: Int
    /// How many bytes the folders may hold together.
    public let maxBytes: Int64

    public init(support: URL = AppPaths.supportDirectory, keep: Int = 60, maxBytes: Int64 = 300 * 1024 * 1024) {
        folder = support.appendingPathComponent("DesignExport", isDirectory: true)
        self.keep = keep
        self.maxBytes = maxBytes
    }

    /// What one export made, as `manifest.json` records it.
    public struct Manifest: Codable, Sendable, Equatable {
        public var generator: Int
        public var fingerprint: String
        public var source: DesignExport.Source
        /// The drag file's name in the folder.
        public var file: String
        /// True when `webflow.json` holds a Webflow copy.
        public var webflow: Bool
        /// The walk stopped at a limit: only the first part is in the layers.
        public var truncated: Bool
        /// The Webflow copy was cut.
        public var webflowTruncated: Bool
        /// Images drawn as grey boxes.
        public var placeholders: Int
        /// The render did not match the pictures, so every image is a grey box.
        public var cropsUntrusted: Bool
        /// What could not go across to Webflow.
        public var dropped: [String]
        public var made: Date
        /// Set when the drag file is the save's own picture as one image, not layers.
        public var picture: LayeredSVG.PictureReason? = nil
    }

    /// A valid entry: its manifest and its files.
    public struct Entry: Sendable {
        public var manifest: Manifest
        public var dragFile: URL
        public var webflowFile: URL?

        /// The SVG Copy for Figma pastes: the drag file itself, for every source but a copy of
        /// an image. Reads the file: call it off the main actor.
        public func figmaSVG() -> String? {
            guard manifest.source != .imageFile else { return nil }
            return try? String(contentsOf: dragFile, encoding: .utf8)
        }

        /// The XscpData JSON Copy for Webflow pastes.
        public func webflowJSON() -> String? {
            webflowFile.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
    }

    /// What a job made, before it is written.
    public struct Output: Sendable {
        public enum Drag: Sendable {
            /// SVG markup, written as `<Title>.svg`.
            case svg(String)
            /// The original picture, cloned as `<Title>.<ext>`.
            case clone(URL)
        }

        public var drag: Drag
        public var webflow: String?
        public var truncated = false
        public var webflowTruncated = false
        public var placeholders = 0
        public var cropsUntrusted = false
        public var dropped: [String] = []
        public var picture: LayeredSVG.PictureReason?

        public init(drag: Drag, webflow: String? = nil, truncated: Bool = false, webflowTruncated: Bool = false,
                    placeholders: Int = 0, cropsUntrusted: Bool = false, dropped: [String] = [], picture: LayeredSVG.PictureReason? = nil) {
            self.drag = drag
            self.webflow = webflow
            self.truncated = truncated
            self.webflowTruncated = webflowTruncated
            self.placeholders = placeholders
            self.cropsUntrusted = cropsUntrusted
            self.dropped = dropped
            self.picture = picture
        }
    }

    // MARK: Fingerprint

    /// The generator version, the source, the title and the size and date of every file the
    /// export reads. A colours save adds its colours, which live in `save.json`. Nil when the
    /// save offers no export. Reads no file contents.
    public static func fingerprint(_ item: SavedItem) -> String? {
        guard let source = DesignExport.source(for: item) else { return nil }
        var parts = ["g\(generator)", source.rawValue, item.title]
        for url in DesignExport.sourceFiles(for: item, source: source) {
            var info = stat()
            if stat(url.path, &info) == 0 {
                parts.append("\(url.lastPathComponent):\(info.st_size):\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)")
            } else {
                parts.append("\(url.lastPathComponent):missing")
            }
        }
        if source == .swatches {
            parts.append((item.save.colours ?? []).map { "\($0.name ?? "")=\($0.hex)" }.joined(separator: ","))
        }
        return parts.joined(separator: "|")
    }

    // MARK: Reading

    /// The folder of one save, or nil for an id that cannot be a folder name.
    public func directory(for id: String) -> URL? {
        guard !id.isEmpty, id.count <= 100, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return folder.appendingPathComponent(id, isDirectory: true)
    }

    /// The entry of a save when it is still valid: its fingerprint matches and its files are
    /// there. Reads only the small manifest and stats files. `touch` marks the folder as used,
    /// so `prune` keeps it.
    public func entry(for item: SavedItem, touch: Bool = true) -> Entry? {
        guard let dir = directory(for: item.id), let fingerprint = Self.fingerprint(item),
              let data = try? Data(contentsOf: dir.appendingPathComponent(Self.manifestName)),
              let manifest = try? Self.decoder.decode(Manifest.self, from: data),
              manifest.generator == Self.generator, manifest.fingerprint == fingerprint,
              Self.isPlainName(manifest.file) else { return nil }
        let drag = dir.appendingPathComponent(manifest.file)
        guard FileManager.default.fileExists(atPath: drag.path) else { return nil }
        let webflow = dir.appendingPathComponent(Self.webflowName)
        let hasWebflow = manifest.webflow && FileManager.default.fileExists(atPath: webflow.path)
        if touch { Self.touch(dir) }
        return Entry(manifest: manifest, dragFile: drag, webflowFile: hasWebflow ? webflow : nil)
    }

    /// The file a drag hands over, when a warm job made it and it is still valid. Never
    /// renders, writes, clones or reads file contents: it reads the manifest, stats the
    /// sources and marks the folder as used.
    public func readyDragFile(for item: SavedItem) -> URL? {
        entry(for: item)?.dragFile
    }

    // MARK: Writing

    /// Writes what a job made for a save and returns its entry. Each file goes under a
    /// temporary name first, then is renamed into place; the manifest comes last.
    @discardableResult
    public func store(_ output: Output, for item: SavedItem, made: Date = Date()) throws -> Entry {
        guard let dir = directory(for: item.id), let source = DesignExport.source(for: item),
              let fingerprint = Self.fingerprint(item) else { throw DesignExportError.noCode }
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let name: String
        switch output.drag {
        case .svg(let svg):
            name = PasteCache.fileName(item.title, extension: "svg", fallback: "Layers")
            try Self.write(Data(svg.utf8), to: dir.appendingPathComponent(name))
        case .clone(let original):
            name = PasteCache.fileName(item.title, extension: original.pathExtension, fallback: "Image")
            try Self.clone(original, to: dir.appendingPathComponent(name))
        }
        let webflow = dir.appendingPathComponent(Self.webflowName)
        if let json = output.webflow {
            try Self.write(Data(json.utf8), to: webflow)
        } else {
            try? fm.removeItem(at: webflow)
        }
        let manifest = Manifest(generator: Self.generator, fingerprint: fingerprint, source: source, file: name,
                                webflow: output.webflow != nil, truncated: output.truncated, webflowTruncated: output.webflowTruncated,
                                placeholders: output.placeholders, cropsUntrusted: output.cropsUntrusted, dropped: output.dropped,
                                // Whole seconds, as the manifest's ISO 8601 date keeps them.
                                made: Date(timeIntervalSince1970: made.timeIntervalSince1970.rounded(.down)), picture: output.picture)
        try Self.write(try Self.encoder.encode(manifest), to: dir.appendingPathComponent(Self.manifestName))
        // Files of an older title, and temporary files a crash left behind.
        let current: Set<String> = [name, Self.webflowName, Self.manifestName]
        for old in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !current.contains(old) {
            try? fm.removeItem(at: dir.appendingPathComponent(old))
        }
        Self.touch(dir)
        prune(keeping: item.id)
        return Entry(manifest: manifest, dragFile: dir.appendingPathComponent(name), webflowFile: output.webflow == nil ? nil : webflow)
    }

    /// Removes the folder of a save that went to the Trash.
    public func remove(id: String) {
        guard let dir = directory(for: id) else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    /// Keeps the `keep` folders used last, within `maxBytes`. The folder used last, and the
    /// one named `keeping`, always stay.
    public func prune(keeping id: String? = nil) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let entries = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return }
        let folders = entries.compactMap { url -> (URL, Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isDirectory == true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.1 > $1.1 }
        var kept = 0
        var bytes: Int64 = 0
        for (index, (url, _)) in folders.enumerated() {
            let size = Self.size(of: url)
            let pinned = index == 0 || url.lastPathComponent == id
            if pinned || (kept < keep && bytes + size <= maxBytes) {
                kept += 1
                bytes += size
            } else {
                try? fm.removeItem(at: url)
            }
        }
    }

    // MARK: Files

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// A name inside the folder, never a path.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.hasPrefix(".") && name != Self.manifestName && name != Self.webflowName
    }

    /// Writes under a temporary name in the same folder, then renames over the target.
    static func write(_ data: Data, to target: URL) throws {
        let temporary = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        try data.write(to: temporary)
        try rename(temporary, to: target)
    }

    /// An APFS clone when the volume allows it, else a plain copy, then renamed into place.
    static func clone(_ source: URL, to target: URL) throws {
        let temporary = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard copyfile(source.path, temporary.path, nil, copyfile_flags_t(COPYFILE_CLONE)) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path])
        }
        try rename(temporary, to: target)
    }

    private static func rename(_ from: URL, to target: URL) throws {
        guard Darwin.rename(from.path, target.path) == 0 else {
            try? FileManager.default.removeItem(at: from)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path])
        }
    }

    /// Marks a folder as used now.
    static func touch(_ dir: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: dir.path)
    }

    static func size(of dir: URL) -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}

// MARK: Making

extension DesignExportCache {
    /// The output of a save that needs no render: an icon's or an SVG image's cleaned SVG, a
    /// copy of an image's original, or swatches. `read` reads a text file up to a number of
    /// bytes, and must never wait for a download. Throws `noCode` when nothing can be made.
    public static func output(for item: SavedItem, read: (URL, Int) -> String?) throws -> Output {
        switch DesignExport.source(for: item) {
        case .iconSVG?:
            guard let url = item.htmlURL, let html = read(url, SVGSanitizer.iconLimit + 1),
                  let svg = IconSVG.standalone(html: html, title: item.title) else { throw DesignExportError.noCode }
            let webflow = (try? WebflowXscp.icon(svg: svg, saveID: item.id, title: item.title)) ?? nil
            return Output(drag: .svg(svg), webflow: webflow?.json)
        case .imageSVG?:
            guard let url = item.imageURL, let text = read(url, SVGSanitizer.imageLimit + 1),
                  let svg = IconSVG.image(svg: text, title: item.title) else { throw DesignExportError.noCode }
            return Output(drag: .svg(svg))
        case .imageFile?:
            guard let url = item.imageURL, FileManager.default.fileExists(atPath: url.path) else { throw DesignExportError.noCode }
            return Output(drag: .clone(url))
        case .swatches?:
            guard let svg = SwatchSVG.make(colours: item.save.colours ?? [], title: item.title) else { throw DesignExportError.noCode }
            return Output(drag: .svg(svg))
        case .layers?, nil:
            throw DesignExportError.noCode
        }
    }

    /// The layers of a section, page or Motion save from its layout, and its Webflow copy, with
    /// images cut from the save's own pictures. Decodes pictures: call it off the main actor.
    public static func output(for item: SavedItem, layout: DesignLayout, options: LayeredSVG.Options = .init()) throws -> Output {
        let crops = CropSources(item: item, layout: layout)
        let background = crops.pageBackground(layout)
        let layers = try LayeredSVG.make(layout, title: item.title, crops: crops, background: background, options: options)
        // A Webflow copy that fails its own check is left out; the layers still go to Figma.
        let webflow = try? WebflowXscp.make(layout, saveID: item.id, title: item.title, background: background)
        return Output(drag: .svg(layers.svg), webflow: webflow?.json, truncated: layers.truncated,
                      webflowTruncated: webflow?.truncated ?? false, placeholders: layers.placeholders,
                      cropsUntrusted: layers.cropsUntrusted, dropped: webflow?.dropped ?? [], picture: layers.picture)
    }
}

// MARK: Messages

extension DesignExportCache.Manifest {
    /// The toast after Copy for Figma.
    public var figmaMessage: String {
        switch picture {
        case .media?: return "Picture copied for Figma. This save is mostly images, video or embeds, which can\u{2019}t become layers."
        case .layout?: return "Picture copied for Figma. Away from its website this code lays out differently, so its layers would be wrong."
        case nil: break
        }
        if truncated { return "Layers copied for Figma. The save is large, so only its first part is there." }
        if cropsUntrusted && placeholders > 0 { return "Layers copied. The layout differs from the screenshot, so images are grey boxes." }
        if placeholders > 0 { return "Layers copied for Figma. Images not in the screenshot are grey boxes." }
        return "Layers copied for Figma"
    }

    /// The toast after Copy for Webflow. Its images stay links to the website, so the fit
    /// check of the screenshot says nothing about them.
    public var webflowMessage: String {
        webflowTruncated || truncated
            ? "Copied for Webflow. The save is large, so only its first part is there."
            : "Copied for Webflow. Paste it in the Webflow Designer in Chrome, Arc, Dia or Edge."
    }
}
