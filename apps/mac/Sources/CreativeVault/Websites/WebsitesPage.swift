import CreativeVaultCore
import SwiftUI

/// 08 Websites: every site saved from. Opening one shows everything taken from it.
struct WebsitesPage: View {
    @Environment(AppModel.self) private var model
    @ViewState private var query = ""
    @ViewState private var headingVisible = true
    @FocusState private var searchFocused: Bool

    private var sites: [Website] {
        let all = model.websites
        let words = SearchText.words(query)
        guard !words.isEmpty else { return all }
        return all.filter { site in words.allSatisfy { SearchText.normalise(site.domain).contains($0) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: "Websites", titleVisible: !headingVisible) { CaptureButton() }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PageHeading(title: "Websites", subtitle: "Every site you saved from. Open one to see everything you took from it.")
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                            .accessibilityHidden(true)
                        TextField("Search websites", text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .focused($searchFocused)
                            .accessibilityLabel("Search websites")
                    }
                    .padding(.horizontal, 16)
                    .frame(width: 324, height: 36)
                    .background(Theme.surfacePage, in: Capsule())
                    .overlay(Capsule().strokeBorder(searchFocused ? Theme.lineFocus : Theme.lineStrong, lineWidth: searchFocused ? 2 : 1))
                    if sites.isEmpty {
                        Text(model.websites.isEmpty ? "Sites you save from show up here." : "No site matches \u{201C}\(query)\u{201D}.")
                            .textStyle(.callout)
                            .fontWeight(.regular)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 20, alignment: .top)], alignment: .leading, spacing: 20) {
                            ForEach(sites) { WebsiteCard(site: $0) }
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

private struct WebsiteCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let site: Website
    @ViewState private var hovering = false

    var body: some View {
        Button {
            withCVAnimation { model.route = .library(.website(site.domain)) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Favicon(url: site.faviconURL, domain: site.domain, size: 32)
                    .padding(.bottom, 12)
                Text(site.domain).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text("\(Formatting.saves(site.saveCount)) · \(Formatting.age(site.lastSaved))")
                    .textStyle(.caption)
                    .fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                HStack(spacing: 8) {
                    ForEach(site.recent) { item in
                        SavePreview(item: item, iconSize: 11)
                            .frame(width: 54, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.lineHairline))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Theme.surfaceControl : Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
            // Lifts and presses like a save card and a folder card; the shadow is its own
            // plain shape that only fades.
            .background {
                RoundedRectangle(cornerRadius: Radius.panel)
                    .fill(Theme.surfaceCard)
                    .shadow(color: Shadows.floatColor, radius: 10, y: 6)
                    .opacity(hovering && !reduceMotion ? 1 : 0)
            }
            .scaleEffect(Motion.liftScale(active: hovering, reduceMotion))
            .offset(y: Motion.liftOffset(active: hovering, reduceMotion))
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.panel))
        }
        .buttonStyle(CardPressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.animation(reduceMotion), value: hovering)
        .accessibilityLabel("\(site.domain), \(Formatting.saves(site.saveCount)), last saved \(Formatting.spokenAge(site.lastSaved))")
    }
}
