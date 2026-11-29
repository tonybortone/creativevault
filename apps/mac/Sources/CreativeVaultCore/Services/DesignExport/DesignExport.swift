import Foundation

/// Editable export for design apps. Copy for Figma pastes an SVG of a save's layers, Copy for
/// Webflow pastes Webflow's own clipboard data, and a drag hands over the layers file once a
/// warm job made it (`DesignExportCache`).
///
/// What a save offers depends on its kind and its files:
/// - A section, page or animation with code: layers made from an offscreen render, for Figma,
///   Webflow and the drag. When the layers would be empty or mostly grey boxes, the save's own
///   picture goes to Figma and the drag instead, as one image layer (`LayeredSVG.PictureReason`).
/// - An icon whose code is an SVG: that SVG, cleaned, for Figma, Webflow and the drag.
/// - An image whose original is an SVG file: that SVG, cleaned, for Figma and the drag.
/// - Any other image: a copy of the original for the drag.
/// - Colours: swatches as SVG, for Figma and the drag.
/// Nothing else is offered.
public enum DesignExport {
    public struct Offer: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// Copy for Figma.
        public static let figma = Offer(rawValue: 1 << 0)
        /// Copy for Webflow.
        public static let webflow = Offer(rawValue: 1 << 1)
        /// A drag gives the layers file, or the original picture, once it is made.
        public static let dragFile = Offer(rawValue: 1 << 2)
    }

    /// Where a save's export comes from.
    public enum Source: String, Codable, Sendable, CaseIterable {
        /// A section, page or Motion save with code: rendered offscreen and walked.
        case layers
        /// An icon whose `code/index.html` is an SVG.
        case iconSVG
        /// An image save whose original is an `.svg` file.
        case imageSVG
        /// An image save in any other format: a copy of the original.
        case imageFile
        /// A colours save: one swatch per colour.
        case swatches
    }

    /// How many bytes of an icon's code are read to tell an SVG apart.
    public static let peekBytes = 512

    /// Where the export of a save comes from, or nil when it offers none. Reads only `save.json`
    /// fields and path extensions, plus, for an icon, the first 512 bytes of its code.
    public static func source(for item: SavedItem) -> Source? {
        switch item.kind {
        case .section, .page, .motion:
            return item.htmlURL != nil ? .layers : nil
        case .icon:
            guard let url = item.htmlURL else { return nil }
            return iconPeek.isSVG(id: item.id, url: url) ? .iconSVG : nil
        case .image:
            guard item.imageURL != nil, let path = item.save.files?.image else { return nil }
            return (path as NSString).pathExtension.lowercased() == "svg" ? .imageSVG : .imageFile
        case .colours:
            return (item.save.colours ?? []).isEmpty ? nil : .swatches
        default:
            return nil
        }
    }

    /// What a save offers: Copy for Figma, Copy for Webflow and the drag file.
    public static func offer(for item: SavedItem) -> Offer {
        source(for: item).map(offer(for:)) ?? []
    }

    public static func offer(for source: Source) -> Offer {
        switch source {
        case .layers, .iconSVG: [.figma, .webflow, .dragFile]
        case .imageSVG, .swatches: [.figma, .dragFile]
        case .imageFile: [.dragFile]
        }
    }

    /// The kinds that can offer a drag file at all.
    public static let dragKinds: Set<SaveKind> = [.section, .page, .motion, .icon, .image, .colours]

    /// The files the export of a save reads, through `save.files`. A warm runs only when every
    /// one of them is on this Mac, and a copy asks for the ones that are not.
    public static func sourceFiles(for item: SavedItem) -> [URL] {
        sourceFiles(for: item, source: source(for: item))
    }

    static func sourceFiles(for item: SavedItem, source: Source?) -> [URL] {
        let files = item.save.files
        let urls: [URL?]
        switch source {
        case .layers?: urls = [item.htmlURL, item.cssURL, item.fileURL(files?.preview), item.fileURL(files?.screenshot)]
        case .iconSVG?: urls = [item.htmlURL]
        case .imageSVG?, .imageFile?: urls = [item.imageURL]
        case .swatches?, nil: urls = []
        }
        var unique: [URL] = []
        for url in urls.compactMap({ $0 }) where !unique.contains(url) { unique.append(url) }
        return unique
    }

    // MARK: Icons

    static let iconPeek = IconPeek()

    /// Lets the icon check ask the app whether a file is on this Mac, from answers the app
    /// already keeps (`CloudDownloads`), instead of asking the file provider on every menu and
    /// card. The check returns nil when it has no answer, and the provider is asked then.
    public static func useLocalCheck(_ check: @escaping @Sendable (URL) -> Bool?) {
        iconPeek.localCheck = check
    }
}

/// Remembers whether an icon's code is an SVG, by save id and the file's size and
/// modification date, so a menu or a card asks the disk once per change. A file not on this
/// Mac yet is never read: it counts as an SVG until it arrives, and a copy then asks for it.
final class IconPeek: @unchecked Sendable {
    private struct Stamp: Equatable {
        var seconds: Int
        var nanoseconds: Int
        var size: Int64
    }

    private let lock = NSLock()
    private var known: [String: (stamp: Stamp, svg: Bool)] = [:]
    private var check: (@Sendable (URL) -> Bool?)?
    let probe: any CloudFileProbe

    init(probe: any CloudFileProbe = SystemCloudFileProbe.shared) {
        self.probe = probe
    }

    /// The app's own answer to "is this file on this Mac", or nil to ask the provider.
    var localCheck: (@Sendable (URL) -> Bool?)? {
        get { lock.withLock { check } }
        set { lock.withLock { check = newValue } }
    }

    func isSVG(id: String, url: URL) -> Bool {
        var info = stat()
        guard stat(url.path, &info) == 0 else {
            // An older iCloud keeps a file it has not downloaded as `.<name>.icloud`.
            return !isLocal(url)
        }
        let stamp = Stamp(seconds: info.st_mtimespec.tv_sec, nanoseconds: info.st_mtimespec.tv_nsec, size: Int64(info.st_size))
        if let entry = lock.withLock({ known[id] }), entry.stamp == stamp { return entry.svg }
        // Not here yet: offered until it arrives, and never cached, since its date may not
        // change when it downloads.
        guard isLocal(url) else { return true }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: DesignExport.peekBytes)) ?? Data()
        let svg = IconSVG.looksLikeSVG(String(decoding: data, as: UTF8.self))
        lock.withLock { known[id] = (stamp, svg) }
        return svg
    }

    /// True when the file is here, or missing: the app's cached answer first, else the
    /// provider's.
    private func isLocal(_ url: URL) -> Bool {
        if let answer = localCheck?(url) { return answer }
        let state = probe.state(of: url)
        return state == .local || state == .missing
    }
}
