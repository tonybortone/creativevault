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

    /// `count` frames from the first to the last, evenly apart, each at most `maxPixel` on its
    /// long side: the animation as pictures, for an AI chat, which cannot play it. Fewer for a
    /// very short video; blank ones are left out when others are not. Empty when the video
    /// cannot be read.
    public static func frames(of video: URL, count: Int, maxPixel: Int) async -> [(seconds: Double, image: CGImage)] {
        let asset = AVURLAsset(url: video)
        guard let length = try? await asset.load(.duration) else { return [] }
        let duration = CMTimeGetSeconds(length)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 20)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 20)
        var frames: [(seconds: Double, image: CGImage)] = []
        for seconds in frameTimes(duration: duration, count: count) {
            if let image = await image(from: generator, at: seconds) { frames.append((seconds, image)) }
        }
        let shown = frames.filter { !isBlank($0.image) }
        return shown.isEmpty ? Array(frames.prefix(1)) : shown
    }

    /// The moments of `frames(of:count:maxPixel:)`: at least a tenth of a second apart, the last
    /// one just before the end, where there is still a frame.
    static func frameTimes(duration: Double, count: Int) -> [Double] {
        guard duration.isFinite, duration > 0.1, count > 1 else { return [0] }
        let last = duration - 0.05
        let shown = min(count, Int(last / 0.1) + 1)
        guard shown > 1 else { return [0] }
        return (0..<shown).map { last * Double($0) / Double(shown - 1) }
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
/// `<support>/Libraries/<library hash>/posters/<save id>-<video size>-<video date>.jpg`,
/// beside its search records and never inside the library, so nothing extra syncs. A
/// recording that changes gets a new picture; an old one of the same save goes, and so do the
/// pictures of saves no longer in the library (`prune`). A recording that cannot be read
/// (a WebM AVFoundation does not open) leaves `<name>.none`, so it is not tried again until
/// it changes.
public final class MotionPosterCache: @unchecked Sendable {
    public let folder: URL
    let probe: any CloudFileProbe
    private let lock = NSLock()
    /// Picture file names to picture files, as far as this run knows.
    private var known: [String: URL] = [:]
    private var decoded = 0

    /// JPEG quality of a picture: a frame of a video, so no loss worth a PNG's size.
    static let quality = 0.85

    public init(folder: URL, probe: any CloudFileProbe = SystemCloudFileProbe.shared) {
        self.folder = folder
        self.probe = probe
    }

    public convenience init(library root: URL, support: URL, probe: any CloudFileProbe = SystemCloudFileProbe.shared) {
        self.init(folder: AppPaths.libraryCacheDirectory(for: root, in: support).appendingPathComponent("posters", isDirectory: true), probe: probe)
    }

    /// How many recordings this cache decoded (tests).
    var decodes: Int { lock.withLock { decoded } }

    /// The start of every file name of a save's pictures: its id, or a hash of an id that is
    /// not letters and digits only.
    static func prefix(for id: String) -> String {
        let name = id.allSatisfy { $0.isLetter || $0.isNumber } ? id : SHA256.hash(data: Data(id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return name + "-"
    }

    /// The recording of a Motion save, when it has one on this Mac.
    func localVideo(of item: SavedItem) -> URL? {
        guard item.kind == .motion, let video = item.videoURL else { return nil }
        return probe.state(of: video) == .local ? video : nil
    }

    /// The picture's file name for the recording as it is now, from the save's id and the
    /// video's size and date. These still read when iCloud took the video's contents back off
    /// this Mac. Nil when they do not (an older iCloud's `.icloud` placeholder) or the save is
    /// not an animation.
    func fileName(for item: SavedItem) -> String? {
        guard item.kind == .motion, let video = item.videoURL,
              let values = try? video.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize
        else { return nil }
        let date = Int(values.contentModificationDate?.timeIntervalSince1970 ?? 0)
        return "\(Self.prefix(for: item.id))\(size)-\(date).jpg"
    }

    /// The picture made before, on disk. Nil when it is not made yet or the save is not an
    /// animation. A recording iCloud took back off this Mac keeps the picture made from it,
    /// so the save never falls back to its preview for that.
    public func cachedFile(for item: SavedItem) -> URL? {
        guard item.kind == .motion, item.videoURL != nil else { return nil }
        if let name = fileName(for: item) {
            if let file = lock.withLock({ known[name] }) { return file }
            let file = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: file.path) {
                lock.withLock { known[name] = file }
                return file
            }
            // A recording here and changed since: its picture is made again, never the old one.
            if localVideo(of: item) != nil { return nil }
        }
        // Not here, and no picture of it as it is: the newest one made of this save.
        return latest(for: item)
    }

    /// The newest picture of a save, whatever recording it came from.
    private func latest(for item: SavedItem) -> URL? {
        let prefix = Self.prefix(for: item.id)
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "jpg" }
        let newest = files.max { a, b in
            let one = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let two = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return one < two
        }
        return newest.map { folder.appendingPathComponent($0.lastPathComponent) }
    }

    /// What is left to do for a save with no picture yet: the recording and the file name to
    /// make, or nil when it is not here or could not be read before.
    private func toMake(_ item: SavedItem) -> (video: URL, name: String)? {
        guard let video = localVideo(of: item), let name = fileName(for: item) else { return nil }
        guard !FileManager.default.fileExists(atPath: folder.appendingPathComponent(name + ".none").path) else { return nil }
        lock.withLock { decoded += 1 }
        return (video, name)
    }

    /// The picture, made now when it is not yet. Nil when the save is not an animation, its
    /// recording is not on this Mac, or the recording cannot be read.
    public func file(for item: SavedItem) async -> URL? {
        if let cached = cachedFile(for: item) { return cached }
        guard let (video, name) = toMake(item) else { return nil }
        return finish(await MotionPoster.frame(of: video), named: name)
    }

    /// `file(for:)` for code that is not async (the index, Make Board).
    public func fileNow(for item: SavedItem) -> URL? {
        if let cached = cachedFile(for: item) { return cached }
        guard let (video, name) = toMake(item) else { return nil }
        return finish(MotionPoster.frameNow(of: video), named: name)
    }

    private func finish(_ frame: CGImage?, named name: String) -> URL? {
        guard let frame else {
            // Not tried again until the recording changes (its name changes with it).
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: folder.appendingPathComponent(name + ".none").path, contents: Data())
            removeOlder(than: name)
            return nil
        }
        return write(frame, named: name)
    }

    /// Removes the pictures, and the notes of recordings that could not be read, of every save
    /// not in `ids`.
    public func prune(keeping ids: Set<String>) {
        let keep = Set(ids.map(Self.prefix(for:)))
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where !name.hasPrefix(".") {
            guard let dash = name.firstIndex(of: "-") else { continue }
            if keep.contains(String(name[...dash])) { continue }
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
        lock.withLock { known = known.filter { keep.contains(String($0.key.prefix { $0 != "-" }) + "-") } }
    }

    /// Removes an older picture or note of the same save, from a recording since replaced.
    private func removeOlder(than name: String) {
        let fm = FileManager.default
        let prefix = String(name.prefix { $0 != "-" }) + "-"
        for old in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasPrefix(prefix) && old != name && old != name + ".none" {
            try? fm.removeItem(at: folder.appendingPathComponent(old))
        }
        lock.withLock { known = known.filter { !$0.key.hasPrefix(prefix) || $0.key == name } }
    }

    private func write(_ frame: CGImage, named name: String) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        let temporary = folder.appendingPathComponent(".\(UUID().uuidString).jpg")
        guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, frame, [kCGImageDestinationLossyCompressionQuality: Self.quality] as CFDictionary)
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
        removeOlder(than: name)
        lock.withLock { known[name] = file }
        return file
    }
}
