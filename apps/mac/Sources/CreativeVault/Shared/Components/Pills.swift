import CreativeVaultCore
import SwiftUI

/// The kind of a save: tinted fill, solid icon, darker label.
struct KindTag: View {
    let kind: SaveKind
    @ViewState private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: kind.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(kind.tones.solid)
                .accessibilityHidden(true)
            Text(kind.displayName)
                .textStyle(.caption)
                .foregroundStyle(kind.tones.text)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(kind.tones.tint, in: RoundedRectangle(cornerRadius: 10))
        .overlay { if hovering { RoundedRectangle(cornerRadius: 10).strokeBorder(kind.tones.soft) } }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Type: \(kind.displayName)")
    }
}

/// Filter pill and option pill. Selected is black, default is white with a hairline.
struct Pill: View {
    let title: String
    let isSelected: Bool
    var size: PillSize = .regular
    let action: () -> Void
    @ViewState private var hovering = false

    enum PillSize { case small, regular }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSelected ? Theme.textOnInverse : (hovering ? Theme.textPrimary : Theme.textSecondary))
                .padding(.horizontal, 12)
                .padding(.vertical, size == .small ? 4 : 5)
                .background(isSelected ? Theme.surfaceInverse : (hovering ? Theme.surfaceRaised : Theme.surfacePage), in: Capsule())
                .overlay { if !isSelected { Capsule().strokeBorder(Theme.lineHairline) } }
                .contentShape(Capsule())
                .contentShape(.focusEffect, Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A row of option pills bound to a value (Light, Dark, Auto; 30 fps, 60 fps).
struct PillPicker<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var label: String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { value, title in
                Pill(title: title, isSelected: selection == value, size: .small) {
                    withCVAnimation { selection = value }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Segmented switch: the white pill slides under the labels (View switch, Written and Video).
struct SegmentedSwitch<Value: Hashable>: View {
    struct Segment {
        let value: Value
        let title: String
        let symbol: String?
        var count: Int? = nil
    }

    let segments: [Segment]
    @Binding var selection: Value
    var label: String
    var large = false
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments, id: \.value) { segment in
                let selected = segment.value == selection
                Button {
                    withCVAnimation { selection = segment.value }
                } label: {
                    HStack(spacing: 6) {
                        if let symbol = segment.symbol {
                            Image(systemName: symbol)
                                .font(.system(size: large ? 14 : 13, weight: .medium))
                                .accessibilityHidden(true)
                        }
                        Text(segment.title)
                            .font(.system(size: large ? 15 : 14, weight: .medium))
                        if let count = segment.count {
                            Text(verbatim: String(count))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                    .padding(.horizontal, large ? 14 : 12)
                    .padding(.vertical, large ? 8 : 6)
                    .background {
                        if selected {
                            Capsule()
                                .fill(Theme.surfaceSelected)
                                .hairlineShadow()
                                .matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                    .contentShape(.focusEffect, Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.surfaceCard, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.lineHairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Green switch for settings rows.
struct CVToggle: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(label, isOn: $isOn)
            .toggleStyle(.switch)
            .tint(Theme.accentGreenSolid)
            .labelsHidden()
            .controlSize(.regular)
            .accessibilityLabel(label)
    }
}

/// Status badge, for example "Connected".
struct StatusBadge: View {
    let title: String
    var tones: AccentTones = .green

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(tones.solid).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(title).textStyle(.caption).foregroundStyle(tones.text)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tones.tint, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Storage meter from the Interaction kit: ticks fill from the left.
struct TickBar: View {
    let value: Double
    var tones: AccentTones = .blue
    var ticks = 40

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<ticks, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(Double(index) / Double(ticks) < value ? tones.solid : Theme.lineHairline)
                    .frame(width: 2.5, height: 18)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Storage used")
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}
