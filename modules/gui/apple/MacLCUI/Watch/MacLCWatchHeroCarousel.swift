/*****************************************************************************
 * MacLCWatchHeroCarousel.swift: the Watch featured carousel
 *****************************************************************************
 * Copyright (C) 2026 Hazen Studio
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation; either version 2.1 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

import SwiftUI

struct MacLCWatchHeroItem: Identifiable, Hashable {
    var title: WatchTitle
    var eyebrow: String
    var id: String { title.id }
}

struct MacLCWatchHeroView: View {
    var items: [MacLCWatchHeroItem]
    var availableHeight: CGFloat

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var index = 0
    @State private var isHovered = false
    @State private var isSwiping = false
    @State private var width: CGFloat = 800
    @State private var manualBump = 0

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var heroHeight: CGFloat {
        if isCompact {
            // Tall like a poster wall: the picture also runs under the bars.
            return max(420, (width * 1.15).rounded())
        }
        return max(360, min(620, (availableHeight * 0.62).rounded()))
    }

    private var current: MacLCWatchHeroItem? {
        guard !items.isEmpty else { return nil }
        return items[min(index, items.count - 1)]
    }

    private var autoAdvanceKey: String {
        "\(items.map(\.id).joined(separator: ","))|\(reduceMotion)|\(isHovered)|\(isSwiping)|\(manualBump)"
    }

    var body: some View {
        let height = heroHeight
        ZStack(alignment: .bottomLeading) {
            if let current {
                background(for: current.title, height: height)
                scrims
                overlayText(for: current, height: height)
                    .id(current.id)
                    .transition(reduceMotion ? .identity : .opacity)
            } else {
                Rectangle().fill(.quaternary)
            }

            if items.count > 1 {
                dots
                if isHovered && !isCompact {
                    chevrons
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: height, idealHeight: height, maxHeight: isCompact ? nil : height)
        .clipped()
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onHover { isHovered = $0 }
        .simultaneousGesture(swipeGesture)
        .onChange(of: items.map(\.id)) {
            if index >= items.count { index = 0 }
        }
        .task(id: autoAdvanceKey) {
            guard items.count > 1, !reduceMotion, !isHovered, !isSwiping else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                advance(by: 1)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilitySummary)
    }

    // MARK: - Background & Scrims

    private func background(for title: WatchTitle, height: CGFloat) -> some View {
        let still = reduceMotion
        return Rectangle()
            .fill(.quaternary)
            .overlay {
                MacLCAsyncImage(url: title.backgroundURL ?? title.posterURL) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                            .transition(still ? .identity : .opacity)
                    }
                }
            }
            .clipped()
            .backgroundExtensionEffect()
            .visualEffect { content, proxy in
                let offset = still ? 0 : -proxy.frame(in: .scrollView(axis: .vertical)).minY
                return content
                    .offset(y: offset > 0 ? offset * 0.45 : 0)
                    .scaleEffect(offset < 0 && height > 0 ? 1 + (-offset / height) : 1, anchor: .bottom)
            }
            .clipShape(HeroBottomClip())
            .accessibilityHidden(true)
    }

    private var scrims: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [.black.opacity(isCompact ? 0.25 : 0.48), .clear],
                startPoint: .leading,
                endPoint: UnitPoint(x: 0.6, y: 0.5)
            )
            LinearGradient(
                colors: [.clear, .black.opacity(isCompact ? 0.82 : 0.72)],
                startPoint: UnitPoint(x: 0.5, y: isCompact ? 0.2 : 0.35),
                endPoint: .bottom
            )
            LinearGradient(
                colors: [.black.opacity(0.32), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 84)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Text & Actions

    private func overlayText(for item: MacLCWatchHeroItem, height: CGFloat) -> some View {
        let title = item.title
        let facts = maclcWatchHeroFacts(for: title)
        let inset: CGFloat = isCompact ? 16 : 40
        let bottomInset: CGFloat = isCompact ? 34 : 40
        let fadeLimit = height * 0.6
        let still = reduceMotion

        return VStack(alignment: .leading, spacing: isCompact ? 4 : 6) {
            if !item.eyebrow.isEmpty {
                Text(item.eyebrow.uppercased())
                    .font(.caption.weight(.semibold))
                    .kerning(0.6)
                    .foregroundStyle(.white.opacity(0.78))
            }

            titleLogoOrName(for: title)
                .padding(.bottom, 2)

            if !facts.isEmpty {
                Text(facts)
                    .font(isCompact ? .caption : .callout)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
            }

            if let summary = title.summary, !summary.isEmpty {
                Text(summary)
                    .font(isCompact ? .subheadline : .body)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(2)
                    .padding(.bottom, isCompact ? 6 : 10)
            } else {
                Spacer().frame(height: isCompact ? 6 : 10)
            }

            HStack(spacing: 12) {
                NavigationLink(value: MacLCWatchRoute.title(title, playNow: true)) {
                    Label("Play", systemImage: "play.fill")
                }
                .maclcGlassButton(prominent: true)
                .accessibilityLabel("Play \(title.name)")

                NavigationLink(value: MacLCWatchRoute.title(title)) {
                    Label("Details", systemImage: "info.circle")
                }
                .maclcGlassButton(prominent: false)
                .accessibilityLabel("Details for \(title.name)")
            }
            .controlSize(isCompact ? .regular : .large)
        }
        .frame(maxWidth: isCompact ? .infinity : 460, alignment: .leading)
        .padding(.leading, inset)
        .padding(.trailing, inset)
        .padding(.bottom, bottomInset)
        .visualEffect { content, proxy in
            let offset = still ? 0 : -proxy.frame(in: .scrollView(axis: .vertical)).minY
            return content.opacity(offset > 0 && fadeLimit > 0 ? max(0, 1 - offset / fadeLimit) : 1)
        }
    }

    @ViewBuilder
    private func titleLogoOrName(for title: WatchTitle) -> some View {
        let nameView = Text(title.name)
            .font((isCompact ? Font.title2 : Font.largeTitle).bold())
            .foregroundStyle(.white)
            .lineLimit(2)

        if let logoURL = title.logoURL {
            MacLCAsyncImage(url: logoURL) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: isCompact ? 220 : 340, maxHeight: isCompact ? 56 : 104, alignment: .leading)
                        .accessibilityLabel(title.name)
                } else {
                    nameView
                }
            }
        } else {
            nameView
        }
    }

    // MARK: - Dots & Chevrons

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { itemIndex, item in
                let active = itemIndex == index
                Button {
                    select(itemIndex)
                } label: {
                    Capsule()
                        .fill(.white.opacity(active ? 1 : 0.4))
                        .frame(width: active ? 20 : 8, height: 8)
                        .frame(width: active ? 28 : 20, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show \(item.title.name)")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .maclcGlassCapsule(interactive: true)
        .frame(maxWidth: .infinity, alignment: isCompact ? .center : .trailing)
        .padding(.horizontal, isCompact ? 16 : 40)
        .padding(.bottom, isCompact ? 8 : 34)
    }

    private var chevrons: some View {
        HStack {
            chevronButton("chevron.left", label: String(localized: "Previous featured title")) {
                advance(by: -1)
            }
            Spacer()
            chevronButton("chevron.right", label: String(localized: "Next featured title")) {
                advance(by: 1)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chevronButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .maclcGlass(in: Circle(), interactive: true)
        .maclcHitTarget()
        .accessibilityLabel(label)
    }

    // MARK: - Navigation & Timing

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                if abs(value.translation.width) > abs(value.translation.height) {
                    isSwiping = true
                }
            }
            .onEnded { value in
                isSwiping = false
                guard items.count > 1, abs(value.translation.width) > abs(value.translation.height) * 1.2 else {
                    return
                }
                if value.translation.width < -40 {
                    advance(by: 1)
                } else if value.translation.width > 40 {
                    advance(by: -1)
                }
            }
    }

    private func advance(by delta: Int) {
        guard !items.isEmpty else { return }
        let next = (index + delta + items.count) % items.count
        select(next)
    }

    private func select(_ target: Int) {
        guard items.indices.contains(target) else { return }
        manualBump += 1
        if reduceMotion {
            index = target
        } else {
            withAnimation(.easeInOut(duration: 0.45)) {
                index = target
            }
        }
    }

    private var accessibilitySummary: String {
        guard let current else { return String(localized: "Featured") }
        var parts = [String(localized: "Featured"), current.title.name]
        let facts = maclcWatchHeroFacts(for: current.title)
        if !facts.isEmpty { parts.append(facts) }
        if let summary = current.title.summary, !summary.isEmpty { parts.append(summary) }
        parts.append("Page \(index + 1) of \(items.count)")
        return parts.joined(separator: ", ")
    }
}

private nonisolated struct HeroBottomClip: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(
            x: rect.minX - 10_000,
            y: rect.minY - 10_000,
            width: rect.width + 20_000,
            height: rect.height + 10_000
        ))
    }
}

private func maclcWatchHeroFacts(for title: WatchTitle) -> String {
    var parts: [String] = []
    if let year = title.releaseInfo, !year.isEmpty {
        parts.append(year)
    }
    for genre in title.genres.prefix(2) where !genre.isEmpty {
        parts.append(genre)
    }
    if let raw = title.imdbRating {
        let cleaned = raw.replacingOccurrences(of: "★", with: "").trimmingCharacters(in: .whitespaces)
        if let value = Double(cleaned), value > 0 {
            parts.append("★ \(cleaned)")
        }
    }
    return parts.joined(separator: " · ")
}

#Preview("Hero") {
    let app = MacLCDemoBackend.makeApp()
    let sample = [
        MacLCWatchHeroItem(
            title: WatchTitle(
                id: "tt0111161",
                type: "movie",
                name: "Sample Feature Film",
                releaseInfo: "2026",
                summary: "A sweeping journey across distant horizons.",
                genres: ["Sci-Fi", "Adventure"],
                imdbRating: "8.4"
            ),
            eyebrow: "POPULAR MOVIE"
        ),
    ]
    NavigationStack {
        MacLCWatchHeroView(items: sample, availableHeight: 720)
    }
    .maclcEnvironment(app)
}
