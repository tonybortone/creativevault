import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Vision

/// Looks at pictures with Apple frameworks only (ImageIO, Core Graphics, Vision), on this Mac.
/// Nothing here touches the network.
public enum ImageFeatures {
    /// Vision work runs one picture at a time in this process. Indexing is serial anyway, and
    /// parallel requests can stall each other while a model fails to load.
    private static let visionLock = NSRecursiveLock()

    static func withVision<T>(_ body: () throws -> T) rethrows -> T {
        visionLock.lock()
        defer { visionLock.unlock() }
        return try body()
    }

    /// Pixel size without decoding the picture.
    public static func pixelSize(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// Decodes a picture so its longer side is at most `maxPixel`, never larger than it is.
    /// Nil for files ImageIO cannot read (SVG, for example).
    public static func image(at url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// A picture sized for reading text: about 1,600 px wide, and only the top of a very tall
    /// page, so a full page screenshot is still read in well under a second.
    public static func imageForText(at url: URL) -> CGImage? {
        guard let size = pixelSize(of: url) else { return nil }
        let scale = min(1, 1600 / size.width)
        let longSide = Int((max(size.width, size.height) * scale).rounded())
        guard let image = image(at: url, maxPixel: max(longSide, 1)) else { return nil }
        let maxHeight = 6000
        guard image.height > maxHeight else { return image }
        return image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: maxHeight))
    }

    // MARK: Colours

    /// Up to `maxColours` main colours with the share of the picture each covers, largest
    /// first. Transparent pixels are left out. Clusters in OKLab, so the result matches what
    /// people see, and it is deterministic: the same picture always gives the same colours.
    public static func dominantColours(of image: CGImage, maxColours: Int = 5) -> [(hex: String, coverage: Double)] {
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }

        // A 5 bit per channel histogram first: 4,096 pixels become a few hundred bins.
        struct Bin { var count: Double; var r: Double; var g: Double; var b: Double }
        var bins: [Int: Bin] = [:]
        var opaque = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3])
            guard alpha >= 128 else { continue }
            // Undo the premultiplied alpha.
            let r = min(255, Double(pixels[index]) * 255 / alpha)
            let g = min(255, Double(pixels[index + 1]) * 255 / alpha)
            let b = min(255, Double(pixels[index + 2]) * 255 / alpha)
            let key = (Int(r) >> 3) << 10 | (Int(g) >> 3) << 5 | (Int(b) >> 3)
            bins[key, default: Bin(count: 0, r: 0, g: 0, b: 0)].count += 1
            bins[key]?.r += r
            bins[key]?.g += g
            bins[key]?.b += b
            opaque += 1
        }
        guard opaque > 0 else { return [] }
        let points: [(lab: OKLab, weight: Double)] = bins
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .map { _, bin in
                (OKLab(red: bin.r / bin.count / 255, green: bin.g / bin.count / 255, blue: bin.b / bin.count / 255), bin.count)
            }

        // Seeds: the most common bins that are clearly apart.
        var centres: [OKLab] = []
        for point in points where centres.count < 8 {
            if centres.allSatisfy({ $0.distance(to: point.lab) > 0.08 }) { centres.append(point.lab) }
        }
        var weights = [Double](repeating: 0, count: centres.count)
        for _ in 0..<6 {
            var sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: centres.count)
            weights = [Double](repeating: 0, count: centres.count)
            for point in points {
                var best = 0
                var bestDistance = Double.infinity
                for (index, centre) in centres.enumerated() {
                    let distance = centre.distance(to: point.lab)
                    if distance < bestDistance { bestDistance = distance; best = index }
                }
                sums[best].0 += point.lab.l * point.weight
                sums[best].1 += point.lab.a * point.weight
                sums[best].2 += point.lab.b * point.weight
                weights[best] += point.weight
            }
            for index in centres.indices where weights[index] > 0 {
                centres[index] = OKLab(l: sums[index].0 / weights[index], a: sums[index].1 / weights[index], b: sums[index].2 / weights[index])
            }
        }

        // Merge clusters that ended up looking the same.
        var merged: [(lab: OKLab, weight: Double)] = []
        for (centre, weight) in zip(centres, weights).sorted(by: { $0.1 > $1.1 }) where weight > 0 {
            if let index = merged.firstIndex(where: { $0.lab.distance(to: centre) < 0.04 }) {
                let total = merged[index].weight + weight
                let a = merged[index].lab
                merged[index] = (
                    OKLab(l: (a.l * merged[index].weight + centre.l * weight) / total,
                          a: (a.a * merged[index].weight + centre.a * weight) / total,
                          b: (a.b * merged[index].weight + centre.b * weight) / total),
                    total
                )
            } else {
                merged.append((centre, weight))
            }
        }
        return merged
            .sorted { $0.weight > $1.weight }
            .map { ($0.lab.hex, $0.weight / opaque) }
            .filter { $0.1 >= 0.02 }
            .prefix(maxColours)
            .map { $0 }
    }

    // MARK: Text

    /// Text Vision recognises in a picture, one line per line found, best guess per line.
    /// Tries the accurate reader first. On a Mac where its model cannot run (Vision throws
    /// after a long wait), the fast reader is used for the rest of the session; the first
    /// reader finds out while the others wait, so the wait is paid once.
    public static func recognisedText(in image: CGImage) throws -> String {
        let state = TextReaderState.shared
        if state.accurateWorks == nil {
            state.probe.lock()
            if state.accurateWorks == nil {
                do {
                    let text = try recognisedText(in: image, level: .accurate)
                    state.accurateWorks = true
                    state.probe.unlock()
                    return text
                } catch {
                    state.accurateWorks = false
                }
            }
            state.probe.unlock()
        }
        if state.accurateWorks == true, let text = try? recognisedText(in: image, level: .accurate) { return text }
        return try recognisedText(in: image, level: .fast)
    }

    /// Whether the accurate text reader runs on this Mac: nil until the first picture is read.
    /// The app can remember a failure between launches and set it to false up front.
    public static var accurateTextReading: Bool? {
        get { TextReaderState.shared.accurateWorks }
        set { TextReaderState.shared.accurateWorks = newValue }
    }

    static func recognisedText(in image: CGImage, level: VNRequestTextRecognitionLevel) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = level == .accurate
        try withVision { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    final class TextReaderState: @unchecked Sendable {
        static let shared = TextReaderState()
        private let lock = NSLock()
        /// Held by the reader that tries the accurate model first.
        let probe = NSLock()
        private var works: Bool?

        var accurateWorks: Bool? {
            get { lock.lock(); defer { lock.unlock() }; return works }
            set { lock.lock(); works = newValue; lock.unlock() }
        }
    }

    // MARK: Feature print

    /// Vision's feature print of a picture, for "looks like" comparisons.
    public static func featurePrint(of image: CGImage) throws -> FeaturePrint? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.preferBackgroundProcessing = true
        request.imageCropAndScaleOption = .scaleFit
        try withVision { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) }
        guard let observation = request.results?.first else { return nil }
        return featurePrint(of: observation, revision: request.revision)
    }

    static func featurePrint(of observation: VNFeaturePrintObservation, revision: Int) -> FeaturePrint? {
        let count = observation.elementCount
        let data = observation.data
        let values: [Float]
        switch observation.elementType {
        case .float:
            guard data.count >= count * 4 else { return nil }
            values = data.withUnsafeBytes { raw in (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) } }
        case .double:
            guard data.count >= count * 8 else { return nil }
            values = data.withUnsafeBytes { raw in (0..<count).map { Float(raw.loadUnaligned(fromByteOffset: $0 * 8, as: Double.self)) } }
        default:
            return nil
        }
        return FeaturePrint(revision: revision, values: values)
    }

    /// Vision's own distance between two pictures' prints, to check `FeaturePrint.distance`.
    static func visionDistance(_ a: CGImage, _ b: CGImage) throws -> Float {
        func observation(_ image: CGImage) throws -> VNFeaturePrintObservation {
            let request = VNGenerateImageFeaturePrintRequest()
            request.imageCropAndScaleOption = .scaleFit
            try withVision { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) }
            guard let result = request.results?.first else { throw CocoaError(.featureUnsupported) }
            return result
        }
        var distance: Float = 0
        try observation(a).computeDistance(&distance, to: observation(b))
        return distance
    }

    // MARK: Hash

    /// SHA256 of files in order, read in 1 MB pieces. Nil when none can be read.
    public static func sha256(of urls: [URL]) -> String? {
        var hasher = SHA256()
        var any = false
        for url in urls {
            guard let handle = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? handle.close() }
            while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                hasher.update(data: chunk)
                any = true
            }
        }
        guard any else { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
