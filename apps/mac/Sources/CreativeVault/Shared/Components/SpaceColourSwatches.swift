import CreativeVaultCore
import SwiftUI

/// The nine space colours as circles, the selected one ringed: the New Space dialog's picker.
struct SpaceColourSwatches: View {
    @Binding var selection: SpaceColour

    var body: some View {
        HStack(spacing: 6) {
            ForEach(SpaceColour.allCases, id: \.self) { colour in
                let selected = colour == selection
                Button {
                    selection = colour
                } label: {
                    ZStack {
                        Circle()
                            .fill(colour.tones.solid)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.08)))
                            .frame(width: 24, height: 24)
                        if selected {
                            Circle().strokeBorder(colour.tones.solid, lineWidth: 2).frame(width: 32, height: 32)
                        }
                    }
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(colour.displayName)
                .accessibilityLabel(colour.displayName)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Colour")
    }
}
