import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A Motion save's picture on this Mac: a frame of its own recording (`motion.mp4`), early in
/// the video but never a blank one (a page still painting, a player still black). Its
/// `preview.webp` was a screenshot the extension took after Save to, and could show the page
/// that scrolled under the area meanwhile; the recording is always the animation.
public enum MotionPoster {
    /// Below this spread of brightness (standard deviation, 0 to 255) a frame is one colour.
    static let blankSpread: Double = 4

    /// The moments looked at, in seconds: the first frame, then every tenth of a second
    /// through the first second.
    static let earlyTimes: [Double] = (0...10).map { Double($0) / 10 }

    /// True when the picture is one colour, give or take a video encoder's noise.
    public static func isBlank(_ image: CGImage) -> Bool {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return false }
        var sum = 0.0
        var squares = 0.0
        let count = Double(side * side)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let value = 0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
            sum += value
            squares += value * value
        }
        let mean = sum / count
        return (max(0, squares / count - mean * mean)).squareRoot() < blankSpread
    }

    /// The frames looked at for a video this long: the early ones, then a tenth of the way in,
    /// for a recording whose first second is all blank.
    static func times(duration: Double) -> [Double] {
        let end = duration.isFinite && duration > 0 ? duration : 1
        var times = earlyTimes.filter { $0 < end }
        if times.isEmpty { times = [0] }
        let tenth = end / 10
        if tenth > 1 { times.append(tenth) }
        return times
    }

    /// The frame that shows the animation: the first one that is not blank among `times`,
    /// else the first frame. Nil when the video cannot be read.
    public static func frame(of video: URL) async -> CGImage? {
        let asset = AVURLAsset(url: video)
        let duration = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 1
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 20)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 20)
        var first: CGImage?
        for seconds in times(duration: duration) {
            guard let image = await image(from: generator, at: seconds) else { continue }
            if !isBlank(image) { return image }
            first = first ?? image
        }
        return first
    }

    /// One frame, through the generator's own queue (never blocking a thread of the caller).
    private static func image(from generator: AVAssetImageGenerator, at seconds: Double) async -> CGImage? {
        await withCheckedContinuation { continuation in
            generator.generateCGImageAsynchronously(for: CMTime(seconds: seconds, preferredTimescale: 600)) { image, _, _ in
                continuation.resume(returning: image)
            }
        }
    }

    /// `frame(of:)` for code that is not async (the index, which runs on its own thread).
    public static func frameNow(of video: URL) -> CGImage? {
        let box = ResultBox()
        let done = DispatchSemaphore(value: 0)
        Task.detached(priority: .utility) {
            box.image = await frame(of: video)
            done.signal()
        }
        done.wait()
        return box.image
    }

    private final class ResultBox: @unchecked Sendable {
        var image: CGImage?
    }
}

/// Where this Mac keeps the pictures of a library's Motion saves:
/// `<support>/Libraries/<library hash>/posters/<save id>-<video size>-<video date>.png`,
/// beside its search records and never inside the library, so nothing extra syncs. A
/// recording that changes gets a new picture; an old one of the same save goes.
public final class MotionPosterCache: @unchecked Sendable {
    public let folder: URL
    let probe: any CloudFileProbe
    private let lock = NSLock()
    /// Video path and stamp to picture file, as far as this run knows.
    private var known: [String: URL] = [:]

    public init(folder: URL, probe: any CloudFileProbe = SystemCloudFileProbe.shared) {
        self.folder = folder
        self.probe = probe
    }

    public convenience init(library root: URL, support: URL, probe: any CloudFileProbe = SystemCloudFileProbe.shared) {
        self.init(folder: AppPaths.libraryCacheDirectory(for: root, in: support).appendingPathComponent("posters", isDirectory: true), probe: probe)
    }

    /// The recording of a Motion save, when it has one on this Mac.
    func localVideo(of item: SavedItem) -> URL? {
        guard item.kind == .motion, let video = item.videoURL else { return nil }
        let state = probe.state(of: video)
        return state == .local ? video : nil
    }

    /// The picture's file name for the recording as it is now, from the save's id and the
    /// video's size and date. Nil when the video is not on this Mac.
    func fileName(for item: SavedItem) -> String? {
        guard let video = localVideo(of: item),
              let values = try? video.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize
        else { return nil }
        let date = Int(values.contentModificationDate?.timeIntervalSince1970 ?? 0)
        let id = item.id.allSatisfy { $0.isLetter || $0.isNumber } ? item.id : SHA256.hash(data: Data(item.id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(id)-\(size)-\(date).png"
    }

    /// The picture made before, on disk. Nil when it is not made yet, or the save is not an
    /// animation, or its recording is not on this Mac.
    public func cachedFile(for item: SavedItem) -> URL? {
        guard let name = fileName(for: item) else { return nil }
        let file = folder.appendingPathComponent(name)
        if lock.withLock({ known[name] }) != nil { return file }
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        lock.withLock { known[name] = file }
        return file
    }

    /// The picture, made now when it is not yet. Nil when the save is not an animation, its
    /// recording is not on this Mac, or the recording cannot be read.
    public func file(for item: SavedItem) async -> URL? {
        if let cached = cachedFile(for: item) { return cached }
        guard let name = fileName(for: item), let video = localVideo(of: item), let frame = await MotionPoster.frame(of: video) else { return nil }
        return write(frame, named: name, for: item)
    }

    /// `file(for:)` for code that is not async (the index).
    public func fileNow(for item: SavedItem) -> URL? {
        if let cached = cachedFile(for: item) { return cached }
        guard let name = fileName(for: item), let video = localVideo(of: item), let frame = MotionPoster.frameNow(of: video) else { return nil }
        return write(frame, named: name, for: item)
    }

    private func write(_ frame: CGImage, named name: String, for item: SavedItem) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        let temporary = folder.appendingPathComponent(".\(UUID().uuidString).png")
        guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, frame, nil)
        guard CGImageDestinationFinalize(destination) else {
            try? fm.removeItem(at: temporary)
            return nil
        }
        try? fm.removeItem(at: file)
        do {
            try fm.moveItem(at: temporary, to: file)
        } catch {
            try? fm.removeItem(at: temporary)
            return fm.fileExists(atPath: file.path) ? file : nil
        }
        // An older picture of the same save, from a recording since replaced, goes.
        let prefix = String(name.prefix { $0 != "-" }) + "-"
        for old in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasPrefix(prefix) && old != name {
            try? fm.removeItem(at: folder.appendingPathComponent(old))
        }
        lock.withLock { known[name] = file }
        return file
    }
}
