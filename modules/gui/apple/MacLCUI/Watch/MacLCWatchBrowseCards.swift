/*****************************************************************************
 * MacLCWatchBrowseCards.swift: Watch services bar, sheet, resume, edit and genre cards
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

// MARK: - Services Bar

struct MacLCWatchServicesBar: View {
    @Environment(WatchStore.self) private var watch
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var selectedCode: String?
    var onSelect: (String?) -> Void

    @State private var showingSheet = false

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }

    var body: some View {
        let services = watch.activeServices
        ScrollView(.horizontal) {
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    if services.isEmpty {
                        Button {
                            showingSheet = true
                        } label: {
                            Label("Choose Services…", systemImage: "slider.horizontal.3")
                        }
                        .maclcGlassButton()
                        .buttonBorderShape(.capsule)
                        .maclcHitTarget()
                    } else {
                        serviceButton("All", isSelected: selectedCode == nil) {
                            onSelect(nil)
                        }
                        ForEach(services) { service in
                            serviceButton(service.name, isSelected: selectedCode == service.code) {
                                onSelect(service.code)
                            }
                        }
                        Button {
                            showingSheet = true
                        } label: {
                            Label("Choose Services…", systemImage: "slider.horizontal.3")
                        }
                        .maclcGlassButton()
                        .buttonBorderShape(.capsule)
                        .maclcHitTarget()
                    }
                }
            }
            .padding(.horizontal, sideInset)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Streaming services")
        .sheet(isPresented: $showingSheet) {
            MacLCWatchServicesSheet()
        }
    }

    private func serviceButton(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .maclcGlassButton(prominent: isSelected)
            .buttonBorderShape(.capsule)
            .maclcHitTarget()
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Services Sheet

struct MacLCWatchServicesSheet: View {
    @Environment(WatchStore.self) private var watch
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCodes: Set<String> = []
    @State private var country = "US"

    private static let commonCountryCodes = [
        "US", "GB", "CA", "AU", "DE", "FR", "ES", "IT", "NL", "SE",
        "NO", "DK", "PL", "PT", "BR", "MX", "AR", "JP", "KR", "IN",
        "SG", "NZ", "IE", "CH", "AT", "BE", "TR",
    ]

    private var availableCountries: [String] {
        var codes = Self.commonCountryCodes
        if !watch.servicesCountry.isEmpty, !codes.contains(watch.servicesCountry) {
            codes.append(watch.servicesCountry)
        }
        if let local = Locale.current.region?.identifier, local.count == 2, !codes.contains(local) {
            codes.append(local)
        }
        return codes.sorted { countryName(for: $0).localizedCaseInsensitiveCompare(countryName(for: $1)) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Pick the services you subscribe to. Watch then lets you browse what's popular on each one.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if watch.knownServices.isEmpty {
                        ContentUnavailableView(
                            "No Services Available",
                            systemImage: "tv",
                            description: Text("No streaming services catalog was found.")
                        )
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                            ForEach(watch.knownServices) { service in
                                serviceTile(service)
                            }
                        }
                    }

                    HStack {
                        Text("Country")
                            .font(.headline)
                        Spacer()
                        Picker("Country", selection: $country) {
                            ForEach(availableCountries, id: \.self) { code in
                                Text("\(countryName(for: code)) (\(code))").tag(code)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    .padding(14)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
                }
                .padding(20)
            }
            .navigationTitle("Choose Services")
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let ordered = watch.knownServices.map(\.code).filter { selectedCodes.contains($0) }
                        watch.setServices(ordered, country: country)
                        dismiss()
                    }
                    .maclcGlassButton(prominent: true)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 540, minHeight: 440)
        #endif
        .presentationDetents([.large])
        .onAppear {
            selectedCodes = Set(watch.activeServices.map(\.code))
            if !watch.servicesCountry.isEmpty {
                country = watch.servicesCountry
            } else if let local = Locale.current.region?.identifier, local.count == 2 {
                country = local
            }
        }
    }

    private func serviceTile(_ service: WatchService) -> some View {
        let isOn = selectedCodes.contains(service.code)
        let shape = RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
        return Button {
            if isOn {
                selectedCodes.remove(service.code)
            } else {
                selectedCodes.insert(service.code)
            }
        } label: {
            HStack(spacing: 10) {
                Text(service.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .background(.background.secondary, in: shape)
            .overlay(shape.strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.1)), lineWidth: isOn ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .maclcHover()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func countryName(for code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }
}

// MARK: - Continue Watching Card

struct MacLCWatchContinueCard: View {
    @Environment(WatchStore.self) private var watch
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var entry: WatchEntry
    var onOpenTitle: (WatchTitle) -> Void

    @State private var isHovered = false

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var cardWidth: CGFloat { isCompact ? 230 : 300 }
    private var cardHeight: CGFloat { (cardWidth * 9 / 16).rounded() }

    private var fraction: Double {
        if let progress = entry.resume?.progress, !progress.isWatched, progress.fraction > 0 {
            return progress.fraction
        }
        return entry.isWatched ? 0 : entry.fraction
    }

    var body: some View {
        // The title page, whose Resume asks before resuming.
        Button {
            onOpenTitle(entry.title)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                MacLCArtwork(url: entry.title.backgroundURL ?? entry.title.posterURL, symbol: "play.tv")
                    .frame(width: cardWidth, height: cardHeight)
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottom) {
                        if fraction > 0.01 {
                            ProgressView(value: min(1, fraction))
                                .progressViewStyle(.linear)
                                .tint(.white)
                                .padding(8)
                        }
                    }
                    .overlay {
                        if isHovered && !isCompact {
                            Image(systemName: "play.fill")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .maclcGlass(in: Circle(), interactive: true)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
                    .maclcCardShadow()

                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if let detail = entry.resume?.detailText, !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(width: cardWidth, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .maclcHover()
        .contextMenu {
            MacLCWatchTitleMenu(title: entry.title)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens the title page")
    }

    private var accessibilityText: String {
        var parts = [entry.title.name]
        if let detail = entry.resume?.detailText, !detail.isEmpty {
            parts.append(detail)
        }
        if fraction > 0.01 {
            parts.append("\(Int((fraction * 100).rounded())) percent watched")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Collection Card (The Edit)

struct MacLCWatchCollectionCard: View {
    @Environment(WatchStore.self) private var watch
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var collection: WatchCollection

    @State private var titles: [WatchTitle] = []
    @State private var isHovered = false

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var cardSize: CGSize {
        isCompact ? CGSize(width: 300, height: 190) : CGSize(width: 356, height: 216)
    }

    private var posterSize: CGSize {
        isCompact ? CGSize(width: 56, height: 84) : CGSize(width: 66, height: 99)
    }

    private static let fanAngles: [Double] = [-14, -7, 0, 7, 14]
    private static let fanDrops: [CGFloat] = [10, 3, 0, 3, 10]

    var body: some View {
        let tint = maclcWatchTint(collection.tintName)
        let shape = RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
        let size = cardSize
        let open = isHovered && !isCompact && !reduceMotion

        NavigationLink(value: MacLCWatchRoute.collection(collection)) {
            ZStack(alignment: .topLeading) {
                shape.fill(.background.secondary)
                shape.fill(LinearGradient(
                    colors: [tint.opacity(0.32), tint.opacity(0.12)],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                ))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: collection.symbolName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(tint)
                        if !collection.kind.isEmpty {
                            Text(kindLabel)
                                .font(.caption2.weight(.semibold))
                                .kerning(0.5)
                                .foregroundStyle(tint)
                                .lineLimit(1)
                        }
                    }

                    Text(collection.title)
                        .font((isCompact ? Font.headline : Font.title3).bold())
                        .lineLimit(2)
                        .padding(.top, 2)

                    Text(collection.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)

                    Spacer(minLength: 4)

                    Text(countText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: isCompact ? 136 : 158, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .padding(isCompact ? 14 : 18)

                fanView(open: open)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, isCompact ? 14 : 18)
                    .padding(.bottom, isCompact ? 14 : 18)
                    .accessibilityHidden(true)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .maclcHover()
        .task(id: collection.id) {
            titles = await watch.titles(in: collection)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kindLabel), \(collection.title), \(collection.subtitle), \(countText)")
    }

    private func fanView(open: Bool) -> some View {
        let pSize = posterSize
        let step: CGFloat = isCompact ? 18 : 22
        let spread: CGFloat = open ? 4 : 0
        // Draw outer cards behind inner cards: 0, 4, 1, 3, 2.
        return ZStack(alignment: .bottom) {
            ForEach([0, 4, 1, 3, 2], id: \.self) { index in
                let offsetFromCenter = CGFloat(index - 2)
                MacLCWatchFanPoster(
                    title: index < titles.count ? titles[index] : nil,
                    size: pSize
                )
                .rotationEffect(.degrees(Self.fanAngles[index] + (open ? Double(index - 2) * 2.5 : 0)))
                .offset(
                    x: offsetFromCenter * (step + spread) - (isCompact ? 34 : 44),
                    y: Self.fanDrops[index] - (open && index == 2 ? 5 : 0)
                )
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.72), value: open)
    }

    private var kindLabel: String {
        switch collection.kind.lowercased() {
        case "theme": String(localized: "THEME")
        case "award": String(localized: "AWARD")
        case "studio": String(localized: "STUDIO")
        case "director": String(localized: "DIRECTOR")
        default: collection.kind.uppercased()
        }
    }

    private var countText: String {
        let count = collection.entryCount > 0 ? collection.entryCount : titles.count
        return maclcWatchTitleCount(count)
    }
}

struct MacLCWatchFanPoster: View {
    var title: WatchTitle?
    var size: CGSize

    var body: some View {
        MacLCArtwork(url: title?.posterURL, symbol: "film", cornerRadius: 6)
            .frame(width: size.width, height: size.height)
            .maclcCardShadow(cornerRadius: 6, opacity: 0.25)
            .accessibilityHidden(true)
    }
}

// MARK: - Genre Tile

struct MacLCWatchGenreTile: View {
    @Environment(WatchStore.self) private var watch
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var genre: String
    var posters: [WatchTitle]
    var route: MacLCWatchRoute?

    @State private var isHovered = false

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var tileSize: CGSize {
        isCompact ? CGSize(width: 164, height: 96) : CGSize(width: 196, height: 110)
    }

    var body: some View {
        if let route {
            NavigationLink(value: route) {
                tileContent
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .maclcHover()
            .accessibilityElement(children: .combine)
            .accessibilityLabel(genre)
        } else {
            tileContent
                .accessibilityElement(children: .combine)
                .accessibilityLabel(genre)
        }
    }

    private var tileContent: some View {
        let size = tileSize
        let tint = maclcWatchGenreTint(genre)
        let shape = RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
        let open = isHovered && !isCompact && !reduceMotion

        return ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [tint.opacity(0.95), tint.opacity(0.68)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            LinearGradient(
                colors: [.black.opacity(0.08), .black.opacity(0.45)],
                startPoint: .top,
                endPoint: .bottom
            )

            Image(systemName: watch.symbolName(forGenre: genre))
                .resizable()
                .scaledToFit()
                .fontWeight(.bold)
                .foregroundStyle(.white.opacity(0.18))
                .frame(width: size.height * 0.9, height: size.height * 0.9)
                .rotationEffect(.degrees(-12))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .offset(x: 12, y: 14)
                .accessibilityHidden(true)

            ForEach(Array(posters.prefix(2).enumerated()), id: \.element.id) { index, title in
                MacLCArtwork(url: title.posterURL, symbol: title.isSeries ? "tv" : "film", cornerRadius: 6)
                    .frame(width: isCompact ? 48 : 58, height: isCompact ? 72 : 87)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(.white.opacity(0.85), lineWidth: 1)
                    )
                    .rotationEffect(.degrees(-10), anchor: .bottomLeading)
                    .offset(
                        x: size.width - (index == 0 ? (isCompact ? 46 : 52) : (isCompact ? 28 : 34)) - (open ? 8 : 0),
                        y: index == 0 ? 12 : 4
                    )
                    .accessibilityHidden(true)
            }

            Text(genre)
                .font((isCompact ? Font.headline : Font.title3).bold())
                .foregroundStyle(.white)
                .lineLimit(2)
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .scaleEffect(open ? 1.03 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.72), value: open)
        .contentShape(shape)
    }
}

private func maclcWatchGenreTint(_ genre: String) -> Color {
    let name: String = switch genre.lowercased() {
    case "action", "western": "orange"
    case "comedy": "yellow"
    case "horror", "mystery": "indigo"
    case "romance", "music": "pink"
    case "sci-fi": "cyan"
    case "drama", "fantasy": "purple"
    case "documentary", "adventure": "green"
    case "thriller": "red"
    case "animation": "mint"
    case "family": "teal"
    case "crime", "war", "history": "brown"
    case "biography", "sport": "blue"
    default: "blue"
    }
    return maclcWatchTint(name)
}

#Preview("Cards") {
    let app = MacLCDemoBackend.makeApp()
    let collection = WatchCollection(
        id: "edit-1",
        title: "Midnight Movies",
        subtitle: "Cult classics that play best after dark",
        kind: "THEME",
        symbolName: "moon.stars.fill",
        tintName: "indigo",
        mediaType: "movie",
        entryCount: 12
    )
    ScrollView {
        VStack(alignment: .leading, spacing: 20) {
            MacLCWatchServicesBar(selectedCode: nil) { _ in }
            MacLCWatchCollectionCard(collection: collection)
            MacLCWatchGenreTile(genre: "Sci-Fi", posters: [], route: nil)
        }
        .padding()
    }
    .maclcEnvironment(app)
}
