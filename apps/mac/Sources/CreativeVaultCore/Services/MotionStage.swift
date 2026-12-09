import CoreGraphics
import Foundation

/// Where an animation's recording sits in the detail's stage: whole, in the middle, at its
/// own shape (never boxed in black bars), with room on every side, and never past one video
/// pixel per point. The stage itself takes the room the detail leaves, so the recording and
/// its controls fit the window at any size. No SwiftUI here, so the rule is tested on its own.
public enum MotionStage {
    /// The room on each side of the recording on a roomy stage.
    public static let inset: CGFloat = 36
    /// The least room on each side, on a small stage.
    public static let minInset: CGFloat = 16
    /// The stage never gets shorter than this, so the play button always fits inside it.
    public static let minHeight: CGFloat = 160

    /// The room on each side: `inset`, less on a small stage (8 % of its short side), never
    /// under `minInset`.
    public static func inset(for stage: CGSize) -> CGFloat {
        min(inset, max(minInset, (min(stage.width, stage.height) * 0.08).rounded()))
    }

    /// The recording's size in the stage. `pixels` is the video's own size.
    public static func videoSize(pixels: CGSize, in stage: CGSize) -> CGSize {
        let pad = inset(for: stage)
        let room = CGSize(width: max(0, stage.width - 2 * pad), height: max(0, stage.height - 2 * pad))
        return PreviewFit.size(natural: PreviewFit.naturalSize(pixels: pixels), available: room, readableLongSide: .greatestFiniteMagnitude)
    }

    /// The video's size before its file is read: the recorded area (`box`, in CSS pixels,
    /// recorded at 2x), else a 16:10 frame.
    public static func expectedPixels(box: Save.Box?) -> CGSize {
        if let width = box?.width, let height = box?.height, width > 0, height > 0 {
            return CGSize(width: width * 2, height: height * 2)
        }
        return CGSize(width: 1600, height: 1000)
    }
}
