import CreativeVaultCore
import SwiftUI

/// 06 Content / Written and 07 Content / Video: posts and videos saved as ideas, by platform.
struct ContentPage: View {
    @Environment(AppModel.self) private var model
    @ViewState private var platform: Platform?
    @ViewState private var headingVisible = true

    private var contentItems: [SavedItem] { model.items(for: .content) }

    private func isVideo(_ item: SavedItem) -> Bool {
        item.kind == .video || Platform(domain: item.domain)?.isVideo == true
    }

    private var shown: [SavedItem] {
        guard let platform else { return contentItems }
        return contentItems.filter { Platform(domain: $0.domain) == platform }
    }

    /// The platforms these saves came from, most saves first.
    private var platformCounts: [(Platform, Int)] {
        var counts: [Platform: Int] = [:]
        for item in contentItems { if let platform = Platform(domain: item.domain) { counts[platform, default: 0] += 1 } }
        return counts.sorted { $0.value == $1.value ? $0.key.name < $1.key.name : $0.value > $1.value }.map { ($0.key, $0.value) }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: "Content", titleVisible: !headingVisible) {
                Button { model.dialog = .addPost } label: { AppLabel("Add a post", icon: .link, iconSize: 16) }
                    .buttonStyle(PillButtonStyle(kind: .primary, height: LibraryToolbar.controlHeight))
                    .fixedSize()
                    .help("Add a post from X, Substack, LinkedIn, Threads, Instagram, YouTube or TikTok by its link")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PageHeading(title: "Content", subtitle: "Posts and videos you saved as ideas")
                    if contentItems.isEmpty {
                        VStack(spacing: 12) {
                            Text("No posts or videos yet")
                                .textStyle(.headline).foregroundStyle(Theme.textPrimary)
                            Text("Paste a link from X, Substack, LinkedIn, Threads, Instagram, YouTube or TikTok.")
                                .textStyle(.callout).fontWeight(.regular).foregroundStyle(Theme.textSecondary)
                            Button { model.dialog = .addPost } label: { AppLabel("Add a post", icon: .link) }
                                .buttonStyle(PillButtonStyle(kind: .secondary))
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                    } else {
                        // One row of filters: All, then each platform with saves, by count.
                        WrapRow(spacing: 8) {
                            Pill(title: "All", isSelected: platform == nil, count: contentItems.count) {
                                withCVAnimation { platform = nil }
                            }
                            ForEach(platformCounts, id: \.0) { item, count in
                                Pill(title: item.name, isSelected: platform == item, count: count) {
                                    withCVAnimation { platform = item }
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Platforms")
                        let posts = shown.filter { !isVideo($0) }
                        let videos = shown.filter { isVideo($0) }
                        if !posts.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                if !videos.isEmpty { SectionLabel(title: "Posts") }
                                VStack(spacing: 4) {
                                    ForEach(posts) { PostRow(item: $0) }
                                }
                            }
                        }
                        if !videos.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                if !posts.isEmpty { SectionLabel(title: "Videos") }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16, alignment: .top)], spacing: 24) {
                                    ForEach(videos) { VideoTile(item: $0) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .tracksPageHeading($headingVisible)
        }
    }
}

/// Lays its children out left to right and wraps onto the next line when the row is full.
struct WrapRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = Self.size(of: subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    /// A child's own width, or the row's when it is wider, so a long one truncates instead of
    /// running past the edge.
    private static func size(of subview: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard width.isFinite, ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = Self.size(of: subviews[index], width: width)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let row = rows.count - 1
            rows[row].width += rows[row].indices.isEmpty ? size.width : size.width + spacing
            rows[row].height = max(rows[row].height, size.height)
            rows[row].indices.append(index)
        }
        return rows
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
        HStack(spacing: 16) {
            Button { model.open(item) } label: {
                HStack(spacing: 16) {
                    SavePreview(item: item, iconSize: 16)
                        .frame(width: 50, height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.lineHairline))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).textStyle(.body).fontWeight(.regular).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        HStack(spacing: 8) {
                            Favicon(url: item.faviconURL, domain: item.domain)
                            Text(meta).textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { model.openSource(item) } label: { AppLabel("Open post", icon: .arrowSquareOut) }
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
                    SavePreview(item: item, iconSize: 22)
                    if item.previewURL != nil {
                        AppIconImage(.playFill, size: 18)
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
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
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
                .padding(.bottom, 16)
            if !model.snapshot.spaces.isEmpty {
                Picker("Save to", selection: $spaceFolder) {
                    ForEach(model.snapshot.spaces) { space in
                        Text(space.name).tag(space.folder)
                    }
                }
                .pickerStyle(.menu)
                .padding(.bottom, 20)
            }
            HStack(spacing: 12) {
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
