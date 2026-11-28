import CoreGraphics
import Foundation

/// What the walker reads from an offscreen render of a save's code: boxes, computed styles and
/// text lines, in CSS pixels relative to the part's top left corner. The JSON keys are short
/// because a page can hold thousands of elements.
public struct DesignLayout: Codable, Sendable, Equatable {
    public var v: Int
    /// The part's width and height.
    public var size: [Double]
    /// The part's top left corner in the document.
    public var origin: [Double]
    /// The render's viewport.
    public var viewport: [Double]
    /// The first opaque `background-color` of `body`, then `html`.
    public var backdrop: String?
    /// True when a limit cut the walk short.
    public var truncated: Bool
    public var root: Element

    public init(v: Int = 1, size: [Double], origin: [Double] = [0, 0], viewport: [Double], backdrop: String? = nil, truncated: Bool = false, root: Element) {
        self.v = v
        self.size = size
        self.origin = origin
        self.viewport = viewport
        self.backdrop = backdrop
        self.truncated = truncated
        self.root = root
    }

    public var width: Double { size.first ?? 0 }
    public var height: Double { size.count > 1 ? size[1] : 0 }
    public var originPoint: CGPoint { CGPoint(x: origin.first ?? 0, y: origin.count > 1 ? origin[1] : 0) }

    /// Decodes the walker's JSON.
    public static func decode(_ data: Data) throws -> DesignLayout {
        try JSONDecoder().decode(DesignLayout.self, from: data)
    }

    public struct Element: Codable, Sendable, Equatable {
        public var tag: String
        public var id: String
        public var cls: [String]
        /// Attributes: links, sources, alt text, roles and `aria-*`. Never `data-*`.
        public var a: [String: String]
        /// x, y, width, height.
        public var r: [Double]
        /// Computed values that differ from `CSSTable.initial`, plus `CSSTable.always`.
        public var s: [String: String]
        /// The markup of an inline `svg`, not yet sanitised.
        public var svg: String?
        /// The line fragments of a painted inline element.
        public var fr: [[Double]]?
        /// True when a transform other than a translation applies.
        public var xf: Bool?
        public var k: [Node]

        public init(tag: String, id: String = "", cls: [String] = [], a: [String: String] = [:], r: [Double], s: [String: String] = [:], svg: String? = nil, fr: [[Double]]? = nil, xf: Bool? = nil, k: [Node] = []) {
            self.tag = tag
            self.id = id
            self.cls = cls
            self.a = a
            self.r = r
            self.s = s
            self.svg = svg
            self.fr = fr
            self.xf = xf
            self.k = k
        }

        enum CodingKeys: String, CodingKey { case tag, id, cls, a, r, s, svg, fr, xf, k }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tag = try c.decode(String.self, forKey: .tag)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
            cls = try c.decodeIfPresent([String].self, forKey: .cls) ?? []
            a = try c.decodeIfPresent([String: String].self, forKey: .a) ?? [:]
            r = try c.decode([Double].self, forKey: .r)
            s = try c.decodeIfPresent([String: String].self, forKey: .s) ?? [:]
            svg = try c.decodeIfPresent(String.self, forKey: .svg)
            fr = try c.decodeIfPresent([[Double]].self, forKey: .fr)
            xf = try c.decodeIfPresent(Bool.self, forKey: .xf)
            k = try c.decodeIfPresent([Node].self, forKey: .k) ?? []
        }

        public var rect: CGRect { DesignLayout.rect(r) }

        /// The computed value, or the initial one when the walker left it out.
        public func style(_ prop: String) -> String {
            s[prop] ?? CSSTable.initial[prop] ?? ""
        }

        public var display: String { style("display") }
        public var isInline: Bool { display == "inline" }
        public var isPositioned: Bool { style("position") != "static" }
        /// The integer `z-index`, or nil for `auto`.
        public var zIndex: Int? { Int(style("z-index")) }
        public var opacity: Double { Double(style("opacity")) ?? 1 }
        public var isVisible: Bool { style("visibility") == "visible" }

        public var backgroundColour: RGBA? {
            guard let colour = CSSColour.parse(style("background-color")), colour.a > 0 else { return nil }
            return colour
        }

        public var hasBackgroundImage: Bool { style("background-image") != "none" && !style("background-image").isEmpty }

        /// Border widths, top, right, bottom, left, counting only sides that draw.
        public var borderWidths: [Double] {
            ["top", "right", "bottom", "left"].map { side in
                let style = self.style("border-\(side)-style")
                guard style != "none", style != "hidden" else { return 0 }
                return CSSLength.px(self.style("border-\(side)-width")) ?? 0
            }
        }

        public var paddings: [Double] {
            ["top", "right", "bottom", "left"].map { CSSLength.px(style("padding-\($0)")) ?? 0 }
        }

        /// True when the element paints something of its own: a background colour or image,
        /// a border or a shadow.
        public var hasOwnPaint: Bool {
            backgroundColour != nil || hasBackgroundImage || borderWidths.contains { $0 > 0 }
                || (style("box-shadow") != "none" && !style("box-shadow").isEmpty)
        }

        /// True when either axis clips its content.
        public var clipsOverflow: Bool {
            let x = style("overflow-x"), y = style("overflow-y")
            return (x != "visible" && x != "") || (y != "visible" && y != "")
        }

        /// The element's attribute, or nil.
        public func attribute(_ name: String) -> String? { a[name] }
    }

    public enum Node: Codable, Sendable, Equatable {
        case element(Element)
        case text(TextRun)

        enum Key: String, CodingKey { case t }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            switch try c.decode(String.self, forKey: .t) {
            case "x": self = .text(try TextRun(from: decoder))
            default: self = .element(try Element(from: decoder))
            }
        }

        public func encode(to encoder: Encoder) throws {
            switch self {
            case .element(let element):
                try element.encode(to: encoder)
                var c = encoder.container(keyedBy: Key.self)
                try c.encode("e", forKey: .t)
            case .text(let run):
                try run.encode(to: encoder)
                var c = encoder.container(keyedBy: Key.self)
                try c.encode("x", forKey: .t)
            }
        }
    }

    /// One text node: its lines, and whether it began or ended with whitespace.
    public struct TextRun: Codable, Sendable, Equatable {
        public var lead: Bool
        public var trail: Bool
        public var l: [Line]

        public init(lead: Bool = false, trail: Bool = false, l: [Line]) {
            self.lead = lead
            self.trail = trail
            self.l = l
        }
    }

    /// One line of a text node: its text, its box and its baseline.
    public struct Line: Codable, Sendable, Equatable {
        public var s: String
        public var r: [Double]
        public var b: Double

        public init(s: String, r: [Double], b: Double) {
            self.s = s
            self.r = r
            self.b = b
        }

        public var rect: CGRect { DesignLayout.rect(r) }
    }

    static func rect(_ r: [Double]) -> CGRect {
        guard r.count >= 4 else { return .zero }
        return CGRect(x: r[0], y: r[1], width: max(0, r[2]), height: max(0, r[3]))
    }
}
