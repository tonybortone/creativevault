import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import CreativeVaultCore

/// A Motion save's picture on this Mac is a frame of its own recording, early but never a
/// blank one, kept in this Mac's caches and never written into the library. Its
/// `preview.webp` only stands in while the video is not here yet.
@Suite("Motion pictures from the recording")
struct MotionPosterTests {
    /// A tiny MP4: `blank` frames of one dark colour, then frames with a light square, at 10 a second.
    static func makeVideo(at url: URL, blank: Int, shown: Int, size: Int = 64) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size,
            AVVideoHeightKey: size,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size,
            kCVPixelBufferHeightKey as String: size,
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for index in 0..<(blank + shown) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, size, size, kCVPixelFormatType_32BGRA, [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(pixels), width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )!
            context.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            if index >= blank {
                context.setFillColor(CGColor(red: 0.95, green: 0.9, blue: 0.2, alpha: 1))
                context.fill(CGRect(x: size / 4, y: size / 4, width: size / 2, height: size / 2))
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            #expect(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }

    /// A Motion save in a temporary library, with its recording and a wrong preview beside it.
    static func motionSave(in library: TempLibrary, blank: Int, shown: Int) async throws -> SavedItem {
        let folder = library.root.appendingPathComponent("spaces/refs/2026-11-28-play-01M8GW7KTN2A88SGPJ52DW7X9K", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await makeVideo(at: folder.appendingPathComponent("motion.mp4"), blank: blank, shown: shown)
        try Sample.png.write(to: folder.appendingPathComponent("preview.webp"))
        var save = Sample.save(kind: .motion, title: "A recording", space: "refs")
        save.files = .init(preview: "preview.webp", video: "motion.mp4")
        return SavedItem(save: save, folderURL: folder, spaceFolder: "refs")
    }

    /// The index and Make Board take a frame with `fileNow`, which waits for AVFoundation. The
    /// app never calls them on the pool (the index has its own thread, Make Board the main
    /// one), and here they run on a thread of their own too: on a pool thread that wait held the
    /// thread for as long as the Mac's video coders did not answer.
    static func now<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await OffPool.run(seconds: 60, work)
    }

    static func files(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    @Test("a frame of one colour is blank, one that shows something is not")
    func blankFrames() throws {
        func image(_ draw: (CGContext) -> Void) -> CGImage {
            let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            draw(context)
            return context.makeImage()!
        }
        let black = image { $0.setFillColor(.black); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 30)) }
        let white = image { $0.setFillColor(.white); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 30)) }
        let shown = image {
            $0.setFillColor(.black); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
            $0.setFillColor(.white); $0.fill(CGRect(x: 10, y: 8, width: 20, height: 14))
        }
        #expect(MotionPoster.isBlank(black))
        #expect(MotionPoster.isBlank(white))
        #expect(!MotionPoster.isBlank(shown))
    }

    @Test("the picture is the first frame that is not blank, early in the video")
    func skipsBlankStart() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 3, shown: 17)
        let video = try #require(item.videoURL)
        let frame = try #require(await MotionPoster.frame(of: video))
        #expect(!MotionPoster.isBlank(frame))
        #expect(frame.width == 64 && frame.height == 64)
    }

    @Test("a video that starts with a picture gives its first frame")
    func firstFrame() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 0, shown: 10)
        let video = try #require(item.videoURL)
        let frame = try #require(await MotionPoster.frame(of: video))
        #expect(!MotionPoster.isBlank(frame))
    }

    @Test("a video blank all through still gives a picture")
    func allBlank() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 10, shown: 0)
        let video = try #require(item.videoURL)
        let frame = try #require(await MotionPoster.frame(of: video))
        #expect(MotionPoster.isBlank(frame))
    }

    @Test("the picture is kept in this Mac's caches, never in the library, and made once")
    func cachedOutsideLibrary() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 3, shown: 7)
        let before = Self.files(in: item.folderURL)
        let posters = MotionPosterCache(library: library.root, support: library.support)
        #expect(posters.cachedFile(for: item) == nil)
        let file = try #require(await posters.file(for: item))
        #expect(file.path.hasPrefix(AppPaths.libraryCacheDirectory(for: library.root, in: library.support).path))
        #expect(!file.path.hasPrefix(library.root.path))
        let picture = try #require(ImageFeatures.image(at: file, maxPixel: 512))
        #expect(!MotionPoster.isBlank(picture))
        // The save's own files are as they were: nothing written into the library.
        #expect(Self.files(in: item.folderURL) == before)
        #expect(posters.cachedFile(for: item) == file)
        #expect(await posters.file(for: item) == file)
        // Another cache on this Mac, as after a relaunch, finds it on disk.
        #expect(MotionPosterCache(library: library.root, support: library.support).cachedFile(for: item) == file)
    }

    @Test("a recording not on this Mac yet gives no picture of its own: the preview stands in")
    func notHereYet() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 0, shown: 5)
        let posters = MotionPosterCache(library: library.root, support: library.support, probe: NotHereProbe())
        #expect(await posters.file(for: item) == nil)
        #expect(posters.cachedFile(for: item) == nil)
    }

    @Test("a save that is not an animation has no recording picture")
    func notMotion() async throws {
        let library = try TempLibrary(copyFixture: false)
        var item = try await Self.motionSave(in: library, blank: 0, shown: 5)
        item.save.kind = .section
        #expect(await MotionPosterCache(library: library.root, support: library.support).file(for: item) == nil)
    }

    @Test("colours, likeness and text of an animation come from its recording, not its preview")
    func indexReadsTheRecording() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 3, shown: 7)
        let posters = MotionPosterCache(library: library.root, support: library.support)
        // Before the picture is made, the preview stands in.
        #expect(DerivedIndexer.pictures(of: item, posters: posters).first == item.fileURL("preview.webp"))
        let file = try #require(await posters.file(for: item))
        #expect(DerivedIndexer.pictures(of: item, posters: posters).first == file)
        #expect(!DerivedIndexer.pictures(of: item, posters: posters).contains(item.fileURL("preview.webp")!))
    }

    // MARK: Review: evicted recordings, Make Board, pruning, failures

    @Test("a picture made before still shows once iCloud takes the recording back off this Mac")
    func evictedKeepsPicture() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 3, shown: 7)
        let video = try #require(item.videoURL)
        let probe = FakeCloudProbe()
        let posters = MotionPosterCache(library: library.root, support: library.support, probe: probe)
        let file = try #require(await posters.file(for: item))
        // Optimize Storage evicts motion.mp4: its size and date still read, its contents do not.
        probe.set(.notDownloaded, for: video)
        let relaunched = MotionPosterCache(library: library.root, support: library.support, probe: probe)
        #expect(posters.cachedFile(for: item) == file)
        #expect(relaunched.cachedFile(for: item) == file)
        #expect(relaunched.fileNow(for: item) == file)
        // So the index keeps looking at the recording's frame, with the same stamp.
        let stamp = DerivedIndexer.stamp(for: item, probe: AlwaysLocalProbe(), posters: posters)
        #expect(DerivedIndexer.pictures(of: item, posters: relaunched) == [file])
        #expect(DerivedIndexer.stamp(for: item, probe: probe, posters: relaunched) == stamp)
    }

    @Test("an evicted recording shown by an older placeholder still finds its picture")
    func placeholderKeepsPicture() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 0, shown: 5)
        let video = try #require(item.videoURL)
        let file = try #require(await MotionPosterCache(library: library.root, support: library.support).file(for: item))
        // Older iCloud leaves `.motion.mp4.icloud` in its place: no size or date to read.
        try FileManager.default.moveItem(at: video, to: video.deletingLastPathComponent().appendingPathComponent(".motion.mp4.icloud"))
        let posters = MotionPosterCache(library: library.root, support: library.support, probe: NotHereProbe())
        #expect(posters.cachedFile(for: item) == file)
    }

    @Test("the picture is a small JPEG, not a full size PNG")
    func smallPicture() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 0, shown: 5)
        let file = try #require(await MotionPosterCache(library: library.root, support: library.support).file(for: item))
        #expect(file.pathExtension == "jpg")
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
    }

    @Test("pictures of saves no longer in the library go")
    func prunes() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 0, shown: 5)
        let posters = MotionPosterCache(library: library.root, support: library.support)
        let file = try #require(await posters.file(for: item))
        posters.prune(keeping: [item.id])
        #expect(FileManager.default.fileExists(atPath: file.path))
        posters.prune(keeping: [])
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(posters.cachedFile(for: item) == nil)
    }

    @Test("the index prunes pictures of deleted saves with their records")
    func indexPrunes() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 0, shown: 5)
        let store = library.store()
        let indexer = DerivedIndexer(store: store, support: library.support)
        let posters = indexer.posters
        let file = try #require(try await Self.now { posters.fileNow(for: item) })
        // What `update` does once nothing is still arriving from iCloud.
        indexer.prune(keeping: [item.id])
        #expect(FileManager.default.fileExists(atPath: file.path))
        indexer.prune(keeping: [])
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("a recording that cannot be read is tried once, not on every index run")
    func failureRemembered() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 0, shown: 5)
        let video = try #require(item.videoURL)
        try Data("not a video at all".utf8).write(to: video)
        let posters = MotionPosterCache(library: library.root, support: library.support)
        #expect(try await Self.now { posters.fileNow(for: item) } == nil)
        #expect(posters.decodes == 1)
        #expect(try await Self.now { posters.fileNow(for: item) } == nil)
        #expect(posters.decodes == 1)
        // After a relaunch too.
        let relaunched = MotionPosterCache(library: library.root, support: library.support)
        #expect(await relaunched.file(for: item) == nil)
        #expect(relaunched.decodes == 0)
        // A new recording is tried again.
        try FileManager.default.removeItem(at: video)
        try await Self.makeVideo(at: video, blank: 0, shown: 5)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: video.path)
        #expect(try await Self.now { relaunched.fileNow(for: item) } != nil)
    }

    @Test("Make Board puts an animation's recording frame on the board, not its preview")
    func boardTakesTheFrame() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await Self.motionSave(in: library, blank: 3, shown: 7)
        let posters = MotionPosterCache(library: library.root, support: library.support)
        let store = library.store()
        let board = try await Self.now { try store.createBoard(from: [item], inSpace: "refs", title: "New board", now: Sample.date, posters: posters) }
        let picture = try #require(board.save.board?.items.first)
        #expect(picture.from == item.id)
        #expect(picture.width == 64 && picture.height == 64, "the 64 px frame, not the 1 px preview")
        let image = try #require(ImageFeatures.image(at: board.folderURL.appendingPathComponent(picture.file), maxPixel: 512))
        #expect(!MotionPoster.isBlank(image))
    }
}

/// Every file is still in iCloud.
private struct NotHereProbe: CloudFileProbe {
    func state(of url: URL) -> CloudFileState { .notDownloaded }
    func requestDownload(_ url: URL) {}
}
