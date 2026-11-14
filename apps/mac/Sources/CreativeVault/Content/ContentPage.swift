import CreativeVaultCore
import SwiftUI

/// 06 Content / Written and 07 Content / Video: posts and videos saved as ideas, by platform.
struct ContentPage: View {
    @Environment(AppModel.self) private var model
    @ViewState private var tab: Tab = .written
    @ViewState private var platform: Platform?

    enum Tab: Hashable { case written, video }

    private var contentItems: [SavedItem] { model.items(for: .content) }

    private func isVideo(_ item: SavedItem) -> Bool {
        item.kind == .video || Platform(domain: item.domain)?.isVideo == true
    }

    private var written: [SavedItem] { contentItems.filter { !isVideo($0) } }
    private var videos: [SavedItem] { contentItems.filter { isVideo($0) } }
    private var tabItems: [SavedItem] { tab == .written ? written : videos }

    private var shown: [SavedItem] {
        guard let platform else { return tabItems }
        return tabItems.filter { Platform(domain: $0.domain) == platform }
    }

    private var platforms: [Platform] { tab == .written ? Platform.written : Platform.video }

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: "Content") {
                Button { model.dialog = .addPost } label: { Label("Add a post", systemImage: "link") }
                    .buttonStyle(PillButtonStyle(kind: .primary))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PageHeading(title: "Content", subtitle: "Posts, articles and videos you saved as ideas, by platform")
                    SegmentedSwitch(
                        segments: [
                            .init(value: Tab.written, title: "Written", symbol: "bubble.left", count: written.count),
                            .init(value: Tab.video, title: "Video", symbol: "video", count: videos.count),
                        ],
                        selection: $tab,
                        label: "Content type",
                        large: true
                    )
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(title: "Platforms")
                        HStack(spacing: 12) {
                            PlatformCard(title: "All", subtitle: "\(tabItems.count) saved", symbol: "square.grid.2x2", domain: nil, selected: platform == nil) {
                                withCVAnimation { platform = nil }
                            }
                            ForEach(platforms) { item in
                                let count = tabItems.filter { Platform(domain: $0.domain) == item }.count
                                PlatformCard(title: item.name, subtitle: "\(item.domain) · \(count)", symbol: nil, domain: item.domain, selected: platform == item) {
                                    withCVAnimation { platform = item }
                                }
                            }
                        }
                    }
                    if shown.isEmpty {
                        VStack(spacing: 10) {
                            Text(tab == .written ? "No posts yet" : "No videos yet")
                                .textStyle(.headline).foregroundStyle(Theme.textPrimary)
                            Text("Paste a link from X, Substack, LinkedIn, Threads, Instagram, YouTube or TikTok.")
                                .textStyle(.callout).fontWeight(.regular).foregroundStyle(Theme.textSecondary)
                            Button { model.dialog = .addPost } label: { Label("Add a post", systemImage: "link") }
                                .buttonStyle(PillButtonStyle(kind: .secondary))
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                    } else if tab == .written {
                        VStack(spacing: 4) {
                            ForEach(shown) { PostRow(item: $0) }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16, alignment: .top)], spacing: 22) {
                            ForEach(shown) { VideoTile(item: $0) }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
        }
        .onChange(of: tab) { platform = nil }
    }
}

private struct PlatformCard: View {
    let title: String
    let subtitle: String
    let symbol: String?
    let domain: String?
    let selected: Bool
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: 7))
                    } else {
                        Text(String(title.prefix(1)))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.textOnInverse)
                            .frame(width: 28, height: 28)
                            .background(Theme.surfaceInverse, in: RoundedRectangle(cornerRadius: 7))
                    }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).textStyle(.label).foregroundStyle(Theme.textPrimary)
                    Text(subtitle).textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(selected ? Theme.surfacePage : (hovering ? Theme.surfaceControl : Theme.surfaceCard), in: RoundedRectangle(cornerRadius: Radius.control))
            .overlay { if selected { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.lineStrong) } }
            .contentShape(RoundedRectangle(cornerRadius: Radius.control))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.control))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PostRow: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var hovering = false

    private var meta: String {
        var parts = [item.domain]
        if let page = item.save.source.pageTitle, !page.isEmpty { parts.append(page) }
        parts.append(Formatting.age(item.createdAt))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            Button { model.open(item) } label: {
                HStack(spacing: 14) {
                    SavePreview(item: item, colourful: model.config.colourfulPreviews, iconSize: 16)
                        .frame(width: 50, height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.lineHairline))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).textStyle(.body).fontWeight(.regular).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        HStack(spacing: 6) {
                            Favicon(url: item.faviconURL, domain: item.domain)
                            Text(meta).textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { model.openSource(item) } label: { Label("Open post", systemImage: "arrow.up.right.square") }
                .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(hovering ? Theme.surfaceRaised : .clear, in: RoundedRectangle(cornerRadius: Radius.control))
        .onHover { hovering = $0 }
        .contextMenu { ItemMenuItems(item: item) }
        .onDeleteCommand { model.requestDelete(item) }
    }
}

private struct VideoTile: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        Button { model.open(item) } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    SavePreview(item: item, colourful: model.config.colourfulPreviews, iconSize: 22)
                    if item.previewURL != nil {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(Theme.surfacePage, in: Circle())
                            .floatShadow()
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
                .overlay(alignment: .topLeading) {
                    Favicon(url: item.faviconURL, domain: item.domain, size: 20).padding(8)
                }
                .overlay(alignment: .bottomTrailing) {
                    if let duration = item.save.motion?.duration {
                        Text(Duration.seconds(duration / 1000).formatted(.time(pattern: .minuteSecond)))
                            .font(CVFonts.mono(size: 12))
                            .foregroundStyle(Theme.textOnToast)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.surfaceToast, in: RoundedRectangle(cornerRadius: 6))
                            .padding(8)
                    }
                }
                Text(item.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text(item.domain).textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { ItemMenuItems(item: item) }
        .accessibilityLabel("\(item.title), video from \(item.domain)")
    }
}

/// Content › Add a post: save a post or video by its link.
struct AddPostDialog: View {
    @Environment(AppModel.self) private var model
    @ViewState private var link = ""
    @ViewState private var spaceFolder = ""
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 440) {
            Text("Add a post")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 8)
            Text("Paste a link to a post, article or video. It is saved as an idea in Content.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            CVTextField(placeholder: "https://", text: $link, focused: focus)
                .focused($focus)
                .onSubmit(submit)
                .padding(.bottom, 14)
            if !model.snapshot.spaces.isEmpty {
                Picker("Save to", selection: $spaceFolder) {
                    ForEach(model.snapshot.spaces) { space in
                        Text(space.name).tag(space.folder)
                    }
                }
                .pickerStyle(.menu)
                .padding(.bottom, 20)
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: submit)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            spaceFolder = model.defaultSpace(askIfNone: false)?.folder ?? ""
            focus = true
            if let clip = NSPasteboard.general.string(forType: .string), clip.hasPrefix("http") { link = clip }
        }
    }

    private func submit() {
        if model.addPost(url: link, into: model.space(spaceFolder)) {
            withCVAnimation { model.dialog = nil }
            model.route = .library(.content)
        }
    }
}
