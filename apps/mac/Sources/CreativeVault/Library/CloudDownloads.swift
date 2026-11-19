import CreativeVaultCore
import Foundation
import Observation

/// The files of a synced library that are not on this Mac yet, as cards and the detail meet
/// them. Asking never reads a file's contents; a file is asked for only when something on screen
/// needs it, so the library never downloads all at once. When a file arrives (the folder watcher
/// says its folder changed, or a light recheck sees it), its token goes up and the view that
/// waits for it loads again.
@MainActor @Observable
final class CloudDownloads {
    static let shared = CloudDownloads()

    /// Bumps when a file asked for is on this Mac, so the view that waits for it loads again.
    private(set) var arrivals: [URL: Int] = [:]

    @ObservationIgnored private var probe: any CloudFileProbe = SystemCloudFileProbe.shared
    /// What a downloading save names: "iCloud", "Dropbox" or another provider.
    @ObservationIgnored private(set) var provider = "iCloud"
    /// The icon of a preview still downloading: a cloud for iCloud Drive, an arrow for others.
    @ObservationIgnored private(set) var icon: AppIcon = .cloudArrowDown
    /// What each file was the last time it was asked about: true when it can be opened now.
    @ObservationIgnored private var known: [URL: Bool] = [:]
    /// Files not on this Mac that a view is waiting for.
    @ObservationIgnored private var waiting: Set<URL> = []
    @ObservationIgnored private var recheck: Task<Void, Never>?

    /// Starts over for the library that just opened.
    func configure(probe: any CloudFileProbe, location: LibraryLocation) {
        self.probe = probe
        provider = location.downloadSource
        icon = location.kind == .iCloudDrive || !location.isSynced ? .cloudArrowDown : .downloadSimple
        known = [:]
        waiting = []
        recheck?.cancel()
        recheck = nil
    }

    /// False only while the file is not downloaded or downloading. A missing file counts as
    /// here: the view shows it as missing, never as downloading. Calls the probe (no file
    /// contents) once per file until its folder changes, so a view body can ask.
    func isLocal(_ url: URL) -> Bool {
        if let answer = known[url] { return answer }
        let state = probe.state(of: url)
        let answer = state == .local || state == .missing
        known[url] = answer
        return answer
    }

    /// Asks the provider for a file, once while it is on its way, and watches for it.
    func request(_ url: URL) {
        guard !isLocal(url), waiting.insert(url).inserted else { return }
        probe.requestDownload(url)
        startRechecking()
    }

    /// `isLocal`, asking for the file when it is not.
    func isLocalOrRequest(_ url: URL) -> Bool {
        if isLocal(url) { return true }
        request(url)
        return false
    }

    /// Asks for every file in the list that is not here, for a save that just opened.
    func requestAll(_ urls: [URL]) {
        for url in urls { request(url) }
    }

    /// The files of `urls` not on this Mac yet, asked for.
    func notLocal(_ urls: [URL]) -> [URL] {
        urls.filter { !isLocalOrRequest($0) }
    }

    func token(for url: URL?) -> Int {
        guard let url else { return 0 }
        return arrivals[url] ?? 0
    }

    /// From the folder watcher: what was learnt about files in those folders is forgotten, and
    /// files a view waits for are looked at again.
    func folderChanged(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let touched = paths.map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        func isTouched(_ url: URL) -> Bool {
            let folder = url.deletingLastPathComponent()
            let candidates = [folder.path + "/", folder.resolvingSymlinksInPath().path + "/"]
            return touched.contains { path in candidates.contains { $0.hasPrefix(path) || path.hasPrefix($0) } }
        }
        for url in known.keys where isTouched(url) { known[url] = nil }
        for url in waiting where isTouched(url) { lookAgain(url) }
    }

    private func lookAgain(_ url: URL) {
        known[url] = nil
        guard isLocal(url) else { return }
        waiting.remove(url)
        arrivals[url, default: 0] += 1
    }

    /// A light recheck every 2 seconds while anything is on its way, for providers whose
    /// downloads the folder watcher does not report.
    private func startRechecking() {
        guard recheck == nil else { return }
        recheck = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                for url in self.waiting { self.lookAgain(url) }
                if self.waiting.isEmpty {
                    self.recheck = nil
                    return
                }
            }
        }
    }
}

extension SavedItem {
    /// Every file the save names, for a save that just opened.
    var downloadableFiles: [URL] {
        var urls: [URL] = []
        let all = [previewURL, screenshotURL, pageScreenshotURL, htmlURL, cssURL, textURL, videoURL, faviconURL].compactMap { $0 }
            + fontURLs + resultURLs + boardImageURLs
        for url in all where !urls.contains(url) { urls.append(url) }
        return urls
    }
}

/// The probe a library opens with. Debug builds only: `CREATIVEVAULT_NOT_DOWNLOADED`, a comma
/// separated list of path parts, makes the files whose path holds one act as not downloaded yet
/// (as a dataless iCloud or Dropbox file does), to check the downloading states on a temporary
/// library. Release builds ignore it (`DevEnvironment`).
enum CloudProbes {
    static var current: any CloudFileProbe {
        if let list = DevEnvironment.value("CREATIVEVAULT_NOT_DOWNLOADED") {
            let parts = list.split(separator: ",").map(String.init).filter { !$0.isEmpty }
            return SimulatedCloudProbe(base: SystemCloudFileProbe.shared, parts: parts)
        }
        return SystemCloudFileProbe.shared
    }
}

/// Files whose path holds one of `parts` act as not downloaded, and asking for them changes
/// nothing. For `CREATIVEVAULT_NOT_DOWNLOADED` in debug builds.
struct SimulatedCloudProbe: CloudFileProbe {
    let base: any CloudFileProbe
    let parts: [String]

    func state(of url: URL) -> CloudFileState {
        if parts.contains(where: { url.path.contains($0) }), FileManager.default.fileExists(atPath: url.path) { return .notDownloaded }
        return base.state(of: url)
    }

    func requestDownload(_ url: URL) {
        guard !parts.contains(where: { url.path.contains($0) }) else { return }
        base.requestDownload(url)
    }
}
