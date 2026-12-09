import CreativeVaultCore
import SwiftUI

/// The kind of a save: tinted fill, solid icon, darker label.
/// The kind of a save. Not clickable, so it has no hover state.
struct KindTag: View {
    let kind: SaveKind
    /// Another name for the kind: Skill for a prompt, "Board · 6".
    var title: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            AppIconImage(kind.icon, size: 14)
                .foregroundStyle(kind.tones.solid)
                .accessibilityHidden(true)
            Text(title ?? kind.displayName)
                .textStyle(.caption)
                .foregroundStyle(kind.tones.text)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(kind.tones.tint, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Type: \(title ?? kind.displayName)")
    }
}

/// Filter pill and option pill. Selected is black, default is the control fill, with no outline.
struct Pill: View {
    let title: String
    let isSelected: Bool
    var size: PillSize = .regular
    /// An icon after the title, such as the close mark of a filter pill.
    var trailingIcon: AppIcon? = nil
    /// A count after the title, quieter than it ("Fonts 3").
    var count: Int? = nil
    let action: () -> Void
    @ViewState private var hovering = false
    @Environment(\.onCardSurface) private var onCard

    enum PillSize { case small, regular }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let count {
                    // Quieter than the title, but a text colour of its own, so it keeps AA.
                    Text(verbatim: String(count)).monospacedDigit()
                        .foregroundStyle(isSelected ? Theme.textOnInverse : (hovering ? Theme.textSecondary : Theme.textTertiary))
                }
                if let trailingIcon {
                    AppIconImage(trailingIcon, size: 11)
                }
            }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSelected ? Theme.textOnInverse : (hovering ? Theme.textPrimary : Theme.textSecondary))
                .padding(.horizontal, 12)
                .padding(.vertical, size == .small ? 4 : 5)
                .background(isSelected ? Theme.surfaceInverse : (hovering ? Theme.fillControlHover : (onCard ? Theme.fillControlOnCard : Theme.fillControl)), in: Capsule())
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
        HStack(spacing: 8) {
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

/// Segmented switch: the chosen segment slides under the labels on a track of the control
/// fill (View switch, Written and Video). No outline.
struct SegmentedSwitch<Value: Hashable>: View {
    struct Segment {
        let value: Value
        let title: String
        let icon: AppIcon?
        var count: Int? = nil
    }

    let segments: [Segment]
    @Binding var selection: Value
    var label: String
    var large = false
    /// A fixed height for the whole switch, so it lines up with a toolbar's buttons.
    var height: CGFloat? = nil
    @Namespace private var pill
    @Environment(\.cvReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(segments, id: \.value) { segment in
                let selected = segment.value == selection
                Button {
                    withCVAnimation { selection = segment.value }
                } label: {
                    HStack(spacing: 8) {
                        if let icon = segment.icon {
                            AppIconImage(icon, size: large ? 18 : 16)
                                .accessibilityHidden(true)
                        }
                        Text(segment.title)
                            .font(.system(size: large ? 15 : 14, weight: .medium))
                        if let count = segment.count {
                            Text(verbatim: String(count))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(selected ? Theme.textSecondary : Theme.textTertiary)
                        }
                    }
                    .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                    .padding(.horizontal, large ? 14 : (height != nil ? 10 : 12))
                    .padding(.vertical, height != nil ? 0 : (large ? 8 : 6))
                    .frame(height: height.map { $0 - 8 })
                    .background {
                        if selected {
                            // Slides between segments; crossfades under Reduce motion.
                            Capsule()
                                .fill(Theme.fillSegment)
                                .hairlineShadow()
                                .matchedGeometryEffect(id: reduceMotion ? "pill-\(segment.title)" : "pill", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                    .contentShape(.focusEffect, Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.fillControl, in: Capsule())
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
        HStack(spacing: 8) {
            Circle().fill(tones.solid).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(title).textStyle(.caption).foregroundStyle(tones.text)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(tones.tint, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Disk meter from the Interaction kit: ticks fill from the left with how full the disk
/// that holds the library is. The library's own share leads in the accent colour when it is
/// big enough to fill a tick; the rest of the used space is neutral, free space is a soft line.
struct DiskBar: View {
    let space: DiskSpace
    let libraryBytes: Int64
    var ticks = 40

    private var usedTicks: Int { Int((space.usedFraction * Double(ticks)).rounded()) }
    private var libraryTicks: Int { min(usedTicks, Int((space.fraction(of: libraryBytes) * Double(ticks)).rounded())) }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<ticks, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(colour(at: index))
                    .frame(width: 2.5, height: 18)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Space on \(space.volumeName)")
        .accessibilityValue("\(Int((space.usedFraction * 100).rounded())) percent full, \(Formatting.bytes(space.free)) free, the library uses \(Formatting.bytes(libraryBytes))")
    }

    private func colour(at index: Int) -> Color {
        if index < libraryTicks { return AccentTones.blue.solid }
        if index < usedTicks { return space.isNearlyFull ? AccentTones.orange.solid : Theme.textTertiary }
        return Theme.lineStrong
    }
}
