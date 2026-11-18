import Accelerate
import Foundation

/// What the Mac worked out about one save by looking at it: its colours, fonts, the text in its
/// pictures and a feature print for "looks like". Kept on this Mac in
/// `<Application Support>/CreativeVault/Libraries/<hash>/derived/<id>.json`, never in the library,
/// rebuilt from the save folder whenever its files change, and never the source of truth:
/// deleting the folder only means the Mac reads the saves again.
public struct DerivedRecord: Codable, Hashable, Sendable {
    /// Bump to have every save read again after a change in how records are made.
    public static let currentVersion = 1

    public var version: Int
    public var id: String
    /// The inputs this record was made from (files, sizes, dates, declared colours and fonts).
    /// A different stamp means the record is stale.
    public var stamp: String
    public var colours: [DerivedColour]
    public var fonts: [DerivedFont]
    /// Text recognised in the preview, screenshot and image, one line per line found.
    public var text: String
    /// False until the text has been read: text is read in a second pass, after every save
    /// has been looked at, because the text model can take a while to load.
    public var textRead: Bool
    public var featurePrint: FeaturePrint?
    /// SHA256 of the code (HTML and CSS) or else of the picture, for exact duplicates.
    public var contentHash: String?
    /// Width over height of the picture that was read.
    public var aspect: Double?

    public init(
        id: String,
        stamp: String,
        colours: [DerivedColour] = [],
        fonts: [DerivedFont] = [],
        text: String = "",
        textRead: Bool = true,
        featurePrint: FeaturePrint? = nil,
        contentHash: String? = nil,
        aspect: Double? = nil
    ) {
        self.version = Self.currentVersion
        self.id = id
        self.stamp = stamp
        self.colours = colours
        self.fonts = fonts
        self.text = text
        self.textRead = textRead
        self.featurePrint = featurePrint
        self.contentHash = contentHash
        self.aspect = aspect
    }
}

/// One colour of a save and how much it counts.
public struct DerivedColour: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable {
        /// From `save.json`, as the extension measured it.
        case save
        /// From the pixels of the preview or image.
        case image
        /// From the saved CSS.
        case css
    }

    public var hex: String
    public var source: Source
    /// Share of the picture (image colours), or the share `save.json` gives.
    public var coverage: Double?
    /// `background`, `text`, `accent` and so on, from `save.json`.
    public var role: String?
    /// How often the CSS sets it.
    public var uses: Int?

    public init(hex: String, source: Source, coverage: Double? = nil, role: String? = nil, uses: Int? = nil) {
        self.hex = hex
        self.source = source
        self.coverage = coverage
        self.role = role
        self.uses = uses
    }

    public var lab: OKLab { OKLab(hex: hex) ?? OKLab(l: 0.5, a: 0, b: 0) }
}

/// A Vision image feature print, kept as plain numbers so it can be stored, compared without
/// Vision and checked in tests. Prints from different Vision revisions are never compared.
public struct FeaturePrint: Hashable, Sendable {
    public var revision: Int
    public var values: [Float]

    public init(revision: Int, values: [Float]) {
        self.revision = revision
        self.values = values
    }

    /// Euclidean distance, the same as `VNFeaturePrintObservation.computeDistance`.
    /// Nil when the two prints cannot be compared.
    public func distance(to other: FeaturePrint) -> Float? {
        guard revision == other.revision, values.count == other.values.count, !values.isEmpty else { return nil }
        var squared: Float = 0
        values.withUnsafeBufferPointer { a in
            other.values.withUnsafeBufferPointer { b in
                vDSP_distancesq(a.baseAddress!, 1, b.baseAddress!, 1, &squared, vDSP_Length(a.count))
            }
        }
        return squared.squareRoot()
    }

    // Revision 2 (macOS 14 and later) gives unit length prints. Measured on the test fixtures:
    // the same capture moved by 3 px is 0.09 apart, the same layout the other way round 0.88,
    // unrelated pictures 0.95 to 1.25. Revision 1 is about 20 times larger.
    private var scale: Float { revision >= 2 ? 1 : 20 }

    /// Distances under this look like the same picture (duplicate guard).
    public var nearDuplicateDistance: Float { 0.25 * scale }
    /// Distances over this do not look alike at all: never shown as "more like this".
    public var unrelatedDistance: Float { 1.05 * scale }

    /// 100 for the same picture, about 50 for the same layout, under 30 for unrelated ones.
    public func percent(distance: Float) -> Int {
        let ratio = distance / (1.25 * scale)
        return Int((100 * max(0, 1 - ratio * ratio)).rounded())
    }
}

extension FeaturePrint: Codable {
    enum CodingKeys: String, CodingKey { case revision, count, data }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        revision = try c.decode(Int.self, forKey: .revision)
        let count = try c.decode(Int.self, forKey: .count)
        let data = try c.decode(Data.self, forKey: .data)
        guard data.count == count * MemoryLayout<Float32>.size else {
            throw DecodingError.dataCorruptedError(forKey: .data, in: c, debugDescription: "Feature print size does not match its count")
        }
        values = data.withUnsafeBytes { raw in
            (0..<count).map { Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(revision, forKey: .revision)
        try c.encode(values.count, forKey: .count)
        var data = Data(capacity: values.count * 4)
        for value in values {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        try c.encode(data, forKey: .data)
    }
}
