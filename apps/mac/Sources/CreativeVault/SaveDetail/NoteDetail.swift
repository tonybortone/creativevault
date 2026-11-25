import CreativeVaultCore
import SwiftUI

/// A note open for writing: the format bar, then the page. It takes the whole detail; a note
/// has no source to show and nothing to look alike.
struct NoteDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var controller = NoteEditorController()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                NoteFormatBar(controller: controller)
                Spacer(minLength: 12)
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(editedLine)
                        .textStyle(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            page
                .background(NoteLooks.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Theme.lineHairline))
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The editor once `note.md` is on this Mac. Until then nothing can be typed, so a note
    /// from another Mac is never written over by an empty page.
    @ViewBuilder
    private var page: some View {
        let cloud = CloudDownloads.shared
        // Read so the page draws again when the file arrives.
        let _ = item.textURL.map { cloud.token(for: $0) }
        if let url = item.textURL, !cloud.isLocal(url) {
            VStack(spacing: 12) {
                AppIconImage(cloud.icon, size: 28).foregroundStyle(Theme.textTertiary)
                Text("This note is still downloading from \(cloud.provider).")
                    .textStyle(.callout)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task { cloud.request(url) }
        } else if model.store?.noteIsTooLong(item) == true {
            // Written in another app past what a note holds: opening it here would cut it short.
            VStack(spacing: 12) {
                AppIconImage(.note, size: 28).foregroundStyle(Theme.textTertiary)
                Text("This note is longer than CreativeVault can edit (1 MB).")
                    .textStyle(.callout)
                    .foregroundStyle(Theme.textSecondary)
                Button("Show in Finder") { model.showInFinder(item) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            NoteEditorView(item: item, controller: controller)
                .id("\(item.id)#\(item.textURL.map { cloud.token(for: $0) } ?? 0)")
        }
    }

    /// "Edited 2 minutes ago · Inspiration", kept current while the note is open.
    private var editedLine: String {
        let place = model.space(item.spaceFolder)?.name ?? item.spaceFolder
        let folder = item.subfolder.map { " \u{203A} \(SpaceFolder(name: $0, saveCount: 0).displayName)" } ?? ""
        return "Edited \(Formatting.spokenAge(item.lastChanged)) \u{00B7} \(place)\(folder)"
    }
}

/// The small bar over a note: the paragraph style, bold, italic, underline, strikethrough,
/// the lists, a checklist, monospaced and a link. Each button says its shortcut in its help.
struct NoteFormatBar: View {
    let controller: NoteEditorController

    private var state: NoteFormatState { controller.state }

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(NoteBlock.Style.allCases, id: \.self) { style in
                    Button {
                        controller.perform(.style(style))
                    } label: {
                        if state.style == style { Label(style.name, systemImage: "checkmark") } else { Text(style.name) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    AppIconImage(.textAa, size: 15)
                    Text(state.style.name).font(.system(size: 13, weight: .medium))
                    AppIconImage(.caretDown, size: 10)
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Theme.surfaceCard, in: Capsule())
                .contentShape(Capsule())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Paragraph style: Title \u{21E7}\u{2318}T, Heading \u{21E7}\u{2318}H, Subheading \u{21E7}\u{2318}J, Body \u{21E7}\u{2318}B, Monospaced \u{21E7}\u{2318}M")
            .accessibilityLabel("Paragraph style, \(state.style.name)")

            divider
            letter("B", .bold, weight: .bold, help: "Bold \u{2318}B")
            letter("I", .italic, italic: true, help: "Italic \u{2318}I")
            letter("U", .underline, underline: true, help: "Underline \u{2318}U")
            letter("S", .strikethrough, strikethrough: true, help: "Strikethrough \u{21E7}\u{2318}X")
            divider
            FormatIconButton(icon: .checkCircle, label: "Checklist", help: "Checklist \u{21E7}\u{2318}L", on: { if case .checklist? = state.list { true } else { false } }()) {
                controller.perform(.list(.checklist(checked: false)))
            }
            Menu {
                Button("Bulleted List") { controller.perform(.list(.bulleted)) }
                Button("Dashed List") { controller.perform(.list(.dashed)) }
                Button("Numbered List") { controller.perform(.list(.numbered)) }
            } label: {
                AppIconImage(.list, size: 16)
                    .foregroundStyle(listOn ? Theme.textOnInverse : Theme.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(listOn ? Theme.surfaceInverse : .clear, in: Circle())
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Lists: bulleted \u{21E7}\u{2318}7, dashed \u{21E7}\u{2318}8, numbered \u{21E7}\u{2318}9")
            .accessibilityLabel("Lists")
            FormatIconButton(icon: .code, label: "Monospaced", help: "Monospaced \u{21E7}\u{2318}M", on: state.style == .monospaced) {
                controller.perform(.style(state.style == .monospaced ? .body : .monospaced))
            }
            FormatIconButton(icon: .link, label: "Link", help: "Add a link \u{2325}\u{2318}K", on: false) {
                controller.perform(.link)
            }
        }
        .padding(4)
        .background(Theme.surfacePage, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.lineHairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Format")
    }

    private var listOn: Bool {
        switch state.list {
        case .bulleted?, .dashed?, .numbered?: true
        default: false
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.lineHairline).frame(width: 1, height: 18).padding(.horizontal, 4)
    }

    /// B, I, U and S drawn in their own style, as the format panels of macOS draw them.
    private func letter(_ text: String, _ inline: NoteText.Inline, weight: Font.Weight = .semibold, italic: Bool = false, underline: Bool = false, strikethrough: Bool = false, help: String) -> some View {
        let on = state.isOn(inline)
        return Button {
            controller.perform(.inline(inline))
        } label: {
            Text(text)
                .font(.system(size: 15, weight: weight))
                .italic(italic)
                .underline(underline)
                .strikethrough(strikethrough)
                .foregroundStyle(on ? Theme.textOnInverse : Theme.textPrimary)
                .frame(width: 30, height: 30)
                .background(on ? Theme.surfaceInverse : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help.components(separatedBy: " ").first ?? text)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A round icon button of the format bar, dark while what it sets is on.
private struct FormatIconButton: View {
    let icon: AppIcon
    let label: String
    let help: String
    let on: Bool
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            AppIconImage(icon, size: 16)
                .foregroundStyle(on ? Theme.textOnInverse : Theme.textPrimary)
                .frame(width: 30, height: 30)
                .background(on ? Theme.surfaceInverse : (hovering ? Theme.surfaceControl : .clear), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
