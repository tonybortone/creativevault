import CreativeVaultCore
import SwiftUI

// How an animation is shared: its recording or its code (`MotionShare`, docs/spec.md
// section 5). The choice is made at the moment of copying, from two buttons or two menu items,
// so nothing is remembered between copies.

/// "Copy video" or "Copy code" with its mark, or "Copied" with a check for a moment after a
/// click, like `CopyForAILabel`.
struct MotionShareLabel: View {
    let share: MotionShare
    let copied: Bool

    var body: some View {
        Label {
            Text(copied ? "Copied" : share.buttonTitle)
                .contentTransition(.opacity)
        } icon: {
            AppIconImage(copied ? .check : share.icon, size: 15)
        }
    }
}

/// The inspector's buttons for an animation: Copy code, then Copy video, the primary, on
/// ⇧⌘C. A save with only one of them shows that one as the primary.
struct MotionShareButtons: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        let options = MotionShare.options(for: item)
        // The primary comes last, at the foot of the inspector, like every save's Copy for AI.
        ForEach(options.reversed()) { share in
            let primary = share == options.first
            let button = Button { model.copyForAI(item, inline: true, share: share) } label: {
                MotionShareLabel(share: share, copied: model.copiedID == item.id && model.copiedShare == share)
            }
            .help(primary ? "\(share.help) (⇧⌘C)" : share.help)
            if primary {
                button
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .large, fullWidth: true))
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            } else {
                button.buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
            }
        }
    }
}

/// Copy Video and Copy Code, for the right click and … menus and the card's Copy capsule.
struct MotionShareMenuItems: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    /// True on the card's capsule, which also says Copied in place (the toast still shows).
    var inline = false

    var body: some View {
        ForEach(MotionShare.options(for: item)) { share in
            Button(share.menuTitle) { model.copyForAI(item, inline: inline, share: share) }
        }
    }
}

/// The copy capsule on an animation's card, shown on hover: with both a video and code it
/// opens a small menu, Copy Video and Copy Code; with one of them it copies that at once.
struct MotionShareCapsule: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        let options = MotionShare.options(for: item)
        let copied = model.copiedID == item.id
        if options.count > 1 {
            Menu {
                MotionShareMenuItems(item: item, inline: true)
            } label: {
                HStack(spacing: 6) {
                    Label {
                        Text(copied ? "Copied" : "Copy").contentTransition(.opacity)
                    } icon: {
                        AppIconImage(copied ? .check : .copy, size: 15)
                    }
                    AppIconImage(.caretDown, size: 11)
                        .foregroundStyle(Theme.textTertiary)
                }
                .modifier(CapsuleLook())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Copy the video or the code")
            .accessibilityLabel("Copy video or code")
        } else {
            let share = options.first ?? .video
            Button { model.copyForAI(item, inline: true, share: share) } label: {
                Group {
                    if options.isEmpty {
                        CopyForAILabel(copied: copied)
                    } else {
                        MotionShareLabel(share: share, copied: copied && model.copiedShare == share)
                    }
                }
                .modifier(CapsuleLook())
            }
            .buttonStyle(.plain)
            .help(options.isEmpty ? "Copy for AI" : share.help)
        }
    }

    /// The card's floating capsule: 13 pt medium on the page surface, with a soft shadow.
    private struct CapsuleLook: ViewModifier {
        func body(content: Content) -> some View {
            content
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.surfacePage, in: Capsule())
                .floatShadow()
        }
    }
}
