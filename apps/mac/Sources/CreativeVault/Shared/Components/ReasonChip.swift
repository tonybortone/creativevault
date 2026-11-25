import CreativeVaultCore
import SwiftUI

/// Why a save matched a search, as a data chip: system text in a hairline capsule, with the
/// matched colour as a dot ("colour 96%", "font Inter 600", "text in image").
struct ReasonChip: View {
    let reason: SearchReason

    private var icon: AppIcon {
        switch reason {
        case .colour: .circleFill
        case .font: .textAa
        case .textInImage: .scan
        case .code: .code
        case .note: .note
        // The prompt and board kinds' own icons.
        case .inPrompt: .note
        case .inCaption: .squaresFour
        case .looksAlike: .copySimple
        case .inHighlights: .quotes
        case .author: .bookOpen
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            if let hex = reason.hex {
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Theme.lineStrong, lineWidth: 0.5))
            } else {
                AppIconImage(icon, size: 12)
                    .foregroundStyle(Theme.textTertiary)
            }
            Text(reason.label)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.surfacePage, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.lineHairline))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Found by \(reason.label)")
    }
}

/// A colour dot to click: copies the hex, or with Option held finds every save with a close
/// colour. Used in the inspector.
struct FindableSwatch: View {
    @Environment(AppModel.self) private var model
    let hex: String
    var size: CGFloat = 24
    @ViewState private var hovering = false

    var body: some View {
        Button {
            if NSEvent.modifierFlags.contains(.option) {
                model.findColour(hex)
            } else {
                model.copyText(hex, confirmation: "\(hex) copied")
            }
        } label: {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(hovering ? Theme.lineFocus : Theme.lineStrong, lineWidth: hovering ? 2 : 0.5))
                .contentShape(Circle())
                .contentShape(.focusEffect, Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(hex). Click to copy, Option click to find saves with this colour")
        .accessibilityLabel("Colour \(hex)")
        .accessibilityHint("Copies the hex value")
        .accessibilityAction(named: "Find saves with this colour") { model.findColour(hex) }
    }
}
