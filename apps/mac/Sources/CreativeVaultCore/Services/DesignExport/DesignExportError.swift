import Foundation

/// Why editable layers could not be made for a save.
public enum DesignExportError: Error, Equatable, Sendable {
    /// The save has no code, or its code could not be read.
    case noCode
    /// The content rules could not be compiled, so nothing may render.
    case renderUnavailable
    /// The saved code did not finish loading in time.
    case loadTimedOut
    /// The saved code failed to load, or the web content process ended.
    case loadFailed
    /// The walk over the render did not finish in time.
    case walkTimedOut
    /// The walk returned something that is not a layout.
    case walkFailed
    /// The whole job ran past its time limit.
    case jobTimedOut
    /// The output did not parse as XML or JSON. Always a bug.
    case invalidOutput
}
