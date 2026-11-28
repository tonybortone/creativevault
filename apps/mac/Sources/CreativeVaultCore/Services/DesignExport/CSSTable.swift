import Foundation

/// The computed CSS properties the walker reads, and their initial values as WebKit
/// serialises them. The one list both the walker (as arguments) and Swift use.
public enum CSSTable {
    private static let sides = ["top", "right", "bottom", "left"]
    private static let corners = ["top-left", "top-right", "bottom-right", "bottom-left"]

    /// Computed property names, in a stable order.
    public static let properties: [String] = {
        var list = ["display", "position", "top", "right", "bottom", "left", "z-index", "float", "visibility", "opacity",
                    "overflow-x", "overflow-y", "box-sizing", "max-width", "min-width", "max-height", "min-height"]
        list += sides.map { "margin-\($0)" }
        list += sides.map { "padding-\($0)" }
        for side in sides { list += ["border-\(side)-width", "border-\(side)-style", "border-\(side)-color"] }
        list += corners.map { "border-\($0)-radius" }
        list += ["background-color", "background-image", "background-clip", "-webkit-background-clip", "box-shadow",
                 "mix-blend-mode", "filter", "transform", "clip", "clip-path", "object-fit", "object-position",
                 "flex-direction", "flex-wrap", "justify-content", "align-items", "align-content", "align-self",
                 "flex-grow", "flex-shrink", "flex-basis", "order", "row-gap", "column-gap", "grid-template-columns",
                 "grid-column-start", "grid-column-end", "grid-row-start", "grid-row-end", "grid-auto-flow",
                 "color", "-webkit-text-fill-color", "font-family", "font-size", "font-weight", "font-style",
                 "line-height", "letter-spacing", "text-align", "text-transform", "text-decoration-line",
                 "white-space", "list-style-type"]
        return list
    }()

    /// Always recorded, whatever their value: what every text run needs.
    public static let always: [String] = [
        "display", "color", "-webkit-text-fill-color", "font-family", "font-size", "font-weight", "font-style",
        "line-height", "letter-spacing", "text-align", "text-transform", "white-space", "visibility",
    ]

    /// Inherited properties, which a child takes from its parent.
    public static let inherited: [String] = [
        "color", "font-family", "font-size", "font-weight", "font-style", "line-height", "letter-spacing",
        "text-align", "text-transform", "white-space", "list-style-type",
    ]

    /// WebKit's computed value of each property on a blank `div` in a blank document. Render
    /// test R6 checks every entry. Properties in `always` and `color` have no fixed initial.
    public static let initial: [String: String] = {
        var map: [String: String] = [
            "display": "block", "position": "static", "top": "auto", "right": "auto", "bottom": "auto", "left": "auto",
            "z-index": "auto", "float": "none", "visibility": "visible", "opacity": "1",
            "overflow-x": "visible", "overflow-y": "visible", "box-sizing": "content-box",
            "max-width": "none", "min-width": "0px", "max-height": "none", "min-height": "0px",
            "background-color": "rgba(0, 0, 0, 0)", "background-image": "none", "background-clip": "border-box",
            "-webkit-background-clip": "border-box", "box-shadow": "none", "mix-blend-mode": "normal",
            "filter": "none", "transform": "none", "clip": "auto", "clip-path": "none", "object-fit": "fill",
            "object-position": "50% 50%", "flex-direction": "row", "flex-wrap": "nowrap", "justify-content": "normal",
            "align-items": "normal", "align-content": "normal", "align-self": "auto", "flex-grow": "0",
            "flex-shrink": "1", "flex-basis": "auto", "order": "0", "row-gap": "normal", "column-gap": "normal",
            "grid-template-columns": "none", "grid-column-start": "auto", "grid-column-end": "auto",
            "grid-row-start": "auto", "grid-row-end": "auto", "grid-auto-flow": "normal",
            "font-style": "normal", "font-weight": "400", "letter-spacing": "normal", "line-height": "normal",
            "text-align": "start", "text-transform": "none", "text-decoration-line": "none", "white-space": "normal",
            "list-style-type": "disc",
        ]
        for side in sides {
            map["margin-\(side)"] = "0px"
            map["padding-\(side)"] = "0px"
            map["border-\(side)-width"] = "0px"
            map["border-\(side)-style"] = "none"
            map["border-\(side)-color"] = "rgb(0, 0, 0)"
        }
        for corner in corners { map["border-\(corner)-radius"] = "0px" }
        return map
    }()
}
