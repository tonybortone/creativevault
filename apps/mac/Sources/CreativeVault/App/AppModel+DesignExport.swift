import AppKit
import CreativeVaultCore
import CreativeVaultRender
import Foundation

/// Why a warm job runs. Hover, focus and selection warms wait while Low Power Mode is on.
enum DesignWarm {
    /// A card or row hovered or keyboard focused for 300 ms.
    case hover
    /// The selection became exactly this save.
    case selection
    /// The detail opened.
    case open
    /// A save captured in the last 2 minutes arrived.
    case capture
}

/// Copy for Figma, Copy for Webflow and the warm jobs behind the drag file (`DesignExport`).
///
/// A warm makes a save's export ahead of time, so a drag can hand over its layers file. It
/// never asks iCloud or another provider for a file: it runs only when every file it reads is
/// on this Mac. A copy is what the person asked for, so it asks for missing files with the
/// usual toast, goes ahead of every warm, and stops a running warm of another save.
///
/// Only the render runs on the main actor. Reading the code, the SVG and Webflow generators,
/// the sanitiser, the XML checks, image encoding and the cache writes run detached.
extension AppModel {
    static let makingLayersMessage = "Making layers\u{2026}"

    /// What the Edit menu's Copy for Figma and Copy for Webflow act on: the open save, else
    /// the one selected save.
    var designExportTarget: SavedItem? {
        if let openItem { return openItem }
        guard selection.count == 1, let id = selection.first else { return nil }
        return item(id: id)
    }

    /// The jobs that make exports, one at a time.
    var designExports: DesignExportQueue {
        if let designExportQueue { return designExportQueue }
        let queue = DesignExportQueue { [weak self] item in
            guard let self else { throw CancellationError() }
            return try await self.performDesignExport(item)
        }
        designExportQueue = queue
        return queue
    }

    // MARK: Copy

    /// Copy for Figma: the save's layers as SVG, as plain text on the clipboard.
    func copyForFigma(_ item: SavedItem) { copyDesign(item, webflow: false) }

    /// Copy for Webflow: Webflow's own clipboard data, for the Webflow Designer in a Chromium
    /// browser.
    func copyForWebflow(_ item: SavedItem) { copyDesign(item, webflow: true) }

    private func copyDesign(_ item: SavedItem, webflow: Bool) {
        let action = webflow ? "Copy for Webflow" : "Copy for Figma"
        let title = item.title
        guard let source = DesignExport.source(for: item), DesignExport.offer(for: source).contains(webflow ? .webflow : .figma) else {
            show(Toast(style: .info, message: "\u{201C}\(title)\u{201D} has no code to make layers from"))
            return
        }
        // The files are asked for on purpose here: the person chose this.
        guard filesHere(DesignExport.sourceFiles(for: item), then: action) else { return }
        let change = NSPasteboard.general.changeCount
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Layers take a render: after 0.4 s without a result, say they are being made.
            let working: Task<Void, Never>? = source == .layers ? Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, let self else { return }
                self.show(Toast(style: .info, message: Self.makingLayersMessage))
            } : nil
            do {
                let entry = try await self.designExport(item)
                let payload = await Task.detached(priority: .userInitiated) { webflow ? entry.webflowJSON() : entry.figmaSVG() }.value
                self.endWorking(working)
                guard let payload else { throw DesignExportError.invalidOutput }
                let message = webflow ? entry.manifest.webflowMessage : entry.manifest.figmaMessage
                let write: () -> Void = { [weak self] in
                    let clip = webflow ? DesignClipboard.webflowItem(json: payload) : DesignClipboard.figmaItem(svg: payload)
                    DesignClipboard.write(clip, to: .general)
                    self?.designClipboardChange = NSPasteboard.general.changeCount
                    self?.show(Toast(style: .success, message: message))
                }
                // Something else was copied while the layers were made: it stays, and the
                // layers wait for a click. A copy the app itself wrote in the meantime, such
                // as a second Copy for Figma of the same save, is not the person's.
                let now = NSPasteboard.general.changeCount
                if now != change && now != self.designClipboardChange {
                    self.show(Toast(style: .info, message: "Layers are ready.", actionTitle: "Copy", action: write))
                } else {
                    write()
                }
            } catch {
                self.endWorking(working)
                // An SVG picture that cannot be cleaned is a failure, not a save without code.
                if error as? DesignExportError == .noCode, source != .imageSVG {
                    self.show(Toast(style: .info, message: "\u{201C}\(title)\u{201D} has no code to make layers from"))
                } else {
                    self.showError("Couldn\u{2019}t make layers for \u{201C}\(title)\u{201D}. Use Copy Image instead.")
                }
            }
        }
    }

    /// Stops the working toast, or takes it away when it is on screen.
    private func endWorking(_ working: Task<Void, Never>?) {
        guard let working else { return }
        working.cancel()
        for toast in toasts where toast.message == Self.makingLayersMessage { dismissToast(toast.id) }
    }

    /// A save's export: from the cache when it is still valid, else made now, ahead of every
    /// warm.
    func designExport(_ item: SavedItem) async throws -> DesignExportCache.Entry {
        let cache = designExportCache
        if let entry = await Task.detached(priority: .userInitiated, operation: { cache.entry(for: item) }).value { return entry }
        return try await designExports.make(item)
    }

    // MARK: Warm

    /// Queues a warm for a save that offers a drag file, unless its export is still valid, a
    /// file it reads is not on this Mac (nothing is asked for), or Low Power Mode is on for a
    /// hover or a selection.
    func warmDesignExport(_ item: SavedItem, reason: DesignWarm) {
        guard libraryState == .ready, DesignExport.offer(for: item).contains(.dragFile) else { return }
        if reason == .hover || reason == .selection, ProcessInfo.processInfo.isLowPowerModeEnabled { return }
        guard DesignExport.sourceFiles(for: item).allSatisfy(cloud.isLocal) else { return }
        guard designExportCache.entry(for: item, touch: false) == nil else { return }
        // A save whose export failed is not tried again on every hover, until its files change.
        if let failed = designExportFailures[item.id], failed == DesignExportCache.fingerprint(item) { return }
        designExports.warm(item)
    }

    /// The selection became exactly one save.
    func selectionChanged(from old: Set<String>) {
        guard selection != old, selection.count == 1, let id = selection.first, let item = item(id: id) else { return }
        warmDesignExport(item, reason: .selection)
    }

    /// Saves captured in the last 2 minutes that were not in the library before, so a fresh
    /// capture is ready before its first drag.
    func warmNewCaptures(after old: LibrarySnapshot) {
        let now = Date()
        let fresh = snapshot.items.filter { now.timeIntervalSince($0.createdAt) <= 120 }
        guard !fresh.isEmpty else { return }
        let known = Set(old.items.lazy.filter { now.timeIntervalSince($0.createdAt) <= 180 }.map(\.id))
        for item in fresh where !known.contains(item.id) { warmDesignExport(item, reason: .capture) }
    }

    /// Saves that went to the Trash lose their exports, and their jobs leave the line. A job
    /// already running for one checks before and after it writes (`performDesignExport`).
    func removeDesignExports(_ ids: Set<String>) {
        designExportQueue?.remove(ids: ids)
        for id in ids { designExportFailures[id] = nil }
        let cache = designExportCache
        Task.detached(priority: .utility) {
            for id in ids { cache.remove(id: id) }
        }
    }

    // MARK: The job

    /// Makes one save's export and writes it to the cache. A section, page or Motion save is
    /// rendered offscreen with the Live tab's lock; the rest need no render.
    func performDesignExport(_ item: SavedItem) async throws -> DesignExportCache.Entry {
        do {
            let entry = try await makeDesignExport(item)
            designExportFailures[item.id] = nil
            return entry
        } catch {
            // Remembered, so warms skip it until its files change. A stopped job is not a failure.
            if !(error is CancellationError), self.item(id: item.id) != nil {
                designExportFailures[item.id] = DesignExportCache.fingerprint(item)
            }
            throw error
        }
    }

    private func makeDesignExport(_ item: SavedItem) async throws -> DesignExportCache.Entry {
        guard let source = DesignExport.source(for: item) else { throw DesignExportError.noCode }
        let cache = designExportCache
        // A job queued twice in a row finds the first one's files.
        if let entry = await Task.detached(priority: .userInitiated, operation: { cache.entry(for: item) }).value { return entry }
        let store = self.store
        let read: @Sendable (URL, Int) -> String? = { url, limit in store?.readText(url, limit: limit) }
        guard source == .layers else {
            try ensureNotTrashed(item)
            return try await stored(item, in: cache) {
                try cache.store(DesignExportCache.output(for: item, read: read), for: item)
            }
        }
        let input = try await Task.detached(priority: .userInitiated) { () throws -> DesignRenderInput in
            guard let url = item.htmlURL, let html = read(url, DesignRenderInput.maxFileBytes),
                  !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DesignExportError.noCode }
            let css = item.cssURL.flatMap { read($0, DesignRenderInput.maxFileBytes) }
            let shot = item.pageScreenshotURL.flatMap(ImageFiles.pixelSize)
            return DesignRenderInput.make(item: item, html: html, css: css, screenshotPixelSize: shot)
        }.value
        try Task.checkCancellation()
        let layout = try await DesignRenderer.shared.layout(input)
        try Task.checkCancellation()
        try ensureNotTrashed(item)
        return try await stored(item, in: cache) {
            try cache.store(DesignExportCache.output(for: item, layout: layout), for: item)
        }
    }

    /// A save that went to the Trash while its job ran gets nothing written.
    private func ensureNotTrashed(_ item: SavedItem) throws {
        guard self.item(id: item.id) != nil else { throw CancellationError() }
    }

    /// Writes an export off the main actor. When the save went to the Trash while it was
    /// written, the folder goes again, so nothing of a trashed save stays.
    private func stored(_ item: SavedItem, in cache: DesignExportCache,
                        _ write: @escaping @Sendable () throws -> DesignExportCache.Entry) async throws -> DesignExportCache.Entry {
        let entry = try await Task.detached(priority: .userInitiated, operation: write).value
        guard self.item(id: item.id) != nil else {
            await Task.detached(priority: .utility) { cache.remove(id: item.id) }.value
            throw CancellationError()
        }
        return entry
    }
}
