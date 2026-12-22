/*****************************************************************************
 * MacLCAddonsView.swift: the Add-ons screen and the install flow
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

/* Replaces the AppKit Watch > Add-ons section (MacLCAddonsSectionViewController).
 * Installed add-ons as rows, Discover as a grid from Cinemeta's add-on
 * catalogs, and one install sheet for every way in (an address, a Discover
 * card, a stremio:// link, reconfiguring): read, review what it adds and who
 * runs it, install, then say what changed. Nothing is installed without the
 * review step. */

import SwiftUI

public struct MacLCAddonsView: View {
    @Environment(AddonsStore.self) private var store
    @Environment(MacLCAppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var catalogID = "community"
    @State private var request: MacLCAddonInstallRequest?
    @State private var removing: AddonInfo?

    public init() {}

    private var query: String { app.searchText.trimmingCharacters(in: .whitespaces) }

    private func matches(_ addon: AddonInfo) -> Bool {
        query.isEmpty || addon.name.localizedCaseInsensitiveContains(query)
            || (addon.summary?.localizedCaseInsensitiveContains(query) ?? false)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !store.hasStreamSource { noSourceCallout }
                installedSection
                discoverSection
            }
            .padding(MacLCMetrics.sideInset)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { request = .address("") } label: {
                    Label("Add from Address", systemImage: "plus")
                }
                .help("Install an add-on from its link")
            }
        }
        .task { await store.loadCatalogs() }
        .refreshable { await store.loadCatalogs(force: true) }
        .sheet(item: $request) { request in
            MacLCAddonInstallSheet(request: request)
        }
        // An alert, not a confirmation dialog: on iPhone and iPad the dialog is
        // a popover anchored to the whole screen, pointing at the first row.
        .alert(removing.map { String(localized: "Remove “\($0.name)”?") } ?? "",
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { addon in
            Button("Remove", role: .destructive) {
                withAnimation(.snappy) { store.remove(addon) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { addon in
            Text(addon.providesStreams
                 ? "Movies and shows will no longer list streams from \(addon.name). You can install it again from Discover."
                 : "You can install it again from Discover.")
        }
        .onChange(of: store.pendingAddress, initial: true) {
            if let address = store.pendingAddress {
                request = .address(address)
                store.pendingAddress = nil
            }
        }
    }

    // MARK: Sections

    private var noSourceCallout: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "play.circle")
                .font(.title)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 6) {
                Text("Add a stream source").font(.headline)
                Text("MacLC finds what to play through add-ons. Install one that finds streams, such as Torrentio, to watch movies and shows.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }

    private var installedSection: some View {
        let addons = store.installed.filter(matches)
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Installed", count: store.installed.count)
            if addons.isEmpty {
                Text("No installed add-on matches “\(query)”.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(addons) { addon in
                        MacLCInstalledAddonRow(addon: addon,
                                               configure: { configure(addon) },
                                               remove: { removing = addon })
                        if addon.id != addons.last?.id { Divider().padding(.leading, 72) }
                    }
                }
                .background(.background.secondary,
                            in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
            }
        }
    }

    private var discoverSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeader("Discover", count: nil)
                Spacer()
                if store.catalogs.count > 1 {
                    MacLCGlassTabBar(
                        items: store.catalogs.map { .init(value: $0.id, title: $0.name) },
                        selection: $catalogID
                    )
                }
            }
            discoverContent
                .maclcTabContent(id: catalogID)
        }
    }

    @ViewBuilder
    private var discoverContent: some View {
        let catalog = store.catalogs.first { $0.id == catalogID } ?? store.catalogs.first
        if let catalog {
            let addons = catalog.addons.filter(matches)
            if addons.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                    ForEach(addons) { addon in
                        MacLCDiscoverAddonCard(addon: addon, isInstalled: store.isInstalled(addon)) {
                            request = .addon(addon)
                        }
                    }
                }
            }
        } else if store.isLoadingCatalogs {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Loading add-on catalogs…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        } else if let error = store.catalogError {
            ContentUnavailableView {
                Label(error.title, systemImage: "wifi.exclamationmark")
            } description: {
                Text(error.detail)
            } actions: {
                Button("Try Again") { Task { await store.loadCatalogs(force: true) } }
                    .maclcGlassButton()
            }
        }
    }

    private func sectionHeader(_ title: String, count: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.title2.bold())
            if let count { Text("\(count)").font(.title3).foregroundStyle(.secondary) }
        }
        .accessibilityAddTraits(.isHeader)
    }

    /// The add-on's page lets people pick options, then gives a new install
    /// link: open it and wait for that link in the sheet.
    private func configure(_ addon: AddonInfo) {
        guard let url = addon.configureURL else { return }
        openURL(url)
        request = .reconfigure(addon)
    }
}

// MARK: - Rows and cards

/// An add-on's logo, or a neutral puzzle-piece tile while it loads or when it has none.
struct MacLCAddonLogo: View {
    var addon: AddonInfo
    var size: CGFloat = 48

    var body: some View {
        MacLCAsyncImage(url: addon.logoURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit().padding(size * 0.08)
            } else {
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Small grey chips for what an add-on adds or serves.
struct MacLCAddonChips: View {
    var addon: AddonInfo
    var body: some View {
        // Narrow rows (iPhone) truncated the labels: fall back to icons.
        ViewThatFits(in: .horizontal) {
            chips(.titleAndIcon)
            chips(.iconOnly)
        }
    }

    private func chips<S: LabelStyle>(_ style: S) -> some View {
        HStack(spacing: 6) {
            ForEach(addon.capabilities.prefix(3), id: \.label) { capability in
                Label(capability.label, systemImage: capability.symbol)
                    .font(.caption)
                    .labelStyle(style)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .help(capability.label)
                    .accessibilityLabel(capability.label)
            }
        }
    }
}

struct MacLCInstalledAddonRow: View {
    var addon: AddonInfo
    var configure: () -> Void
    var remove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            MacLCAddonLogo(addon: addon)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(addon.name).font(.headline).lineLimit(2).layoutPriority(1)
                    Text(addon.version).font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                    if !addon.isRemovable {
                        Text("Built in")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }
                if let summary = addon.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if addon.requiresConfiguration {
                    Label("Needs setup before it works", systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                MacLCAddonChips(addon: addon).padding(.top, 2)
            }
            Spacer(minLength: 8)
            if addon.configureURL != nil || addon.isRemovable {
                Menu {
                    if addon.configureURL != nil {
                        Button(action: configure) { Label("Configure…", systemImage: "slider.horizontal.3") }
                    }
                    if addon.isRemovable {
                        Button(role: .destructive, action: remove) { Label("Remove…", systemImage: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .maclcHitTarget()
                }
                .menuStyle(.button)
                .maclcGlassButton()
                .buttonBorderShape(.circle)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Options for \(addon.name)")
            }
        }
        .padding(14)
        .contentShape(Rectangle())
        .contextMenu {
            if addon.configureURL != nil { Button("Configure…", action: configure) }
            if addon.isRemovable { Button("Remove…", role: .destructive, action: remove) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct MacLCDiscoverAddonCard: View {
    var addon: AddonInfo
    var isInstalled: Bool
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    MacLCAddonLogo(addon: addon, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(addon.name).font(.headline).lineLimit(1)
                        Text(addon.types.prefix(3).map(AddonInfo.label(forType:)).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if isInstalled {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                            .accessibilityLabel("Installed")
                    } else {
                        Text("Get")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 5)
                            .foregroundStyle(.tint)
                            .maclcGlassCapsule(interactive: true)
                    }
                }
                Text(addon.summary ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                MacLCAddonChips(addon: addon)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary,
                        in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
        }
        .buttonStyle(.plain)
        .maclcHover()
        .accessibilityHint(isInstalled ? "Installed" : "Shows what it adds before installing")
    }
}

// MARK: - Install sheet

/// What the install sheet starts from.
enum MacLCAddonInstallRequest: Identifiable {
    /// An address to read (may be empty: the sheet asks for one).
    case address(String)
    /// A Discover card: the manifest is already here.
    case addon(AddonInfo)
    /// Configure was opened for this add-on; the sheet waits for its new link.
    case reconfigure(AddonInfo)

    var id: String {
        switch self {
        case .address(let address): "address:\(address)"
        case .addon(let addon): "addon:\(addon.id)"
        case .reconfigure(let addon): "reconfigure:\(addon.id)"
        }
    }
}

struct MacLCAddonInstallSheet: View {
    var request: MacLCAddonInstallRequest
    @Environment(AddonsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private enum Step: Equatable {
        case address, reading, review(AddonInfo), done(AddonInfo), failed(AddonError)
    }
    @State private var step: Step = .address
    @State private var address = ""
    @FocusState private var addressFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                    .animation(.snappy, value: step)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(title)
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if case .done = step {} else { Button("Cancel") { dismiss() } }
                }
                // Back to the address that led here (an add-on picked in the
                // catalog starts at review, with nothing before it).
                if case .review = step, case .address = request {
                    ToolbarItem(placement: .navigation) {
                        Button("Back", systemImage: "chevron.backward") {
                            step = .address
                            addressFocused = true
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 440)
        #endif
        .presentationDetents([.large])
        .onAppear(perform: start)
    }

    private var title: String {
        switch step {
        case .address: if case .reconfigure(let addon) = request { String(localized: "Configure \(addon.name)") } else { String(localized: "Add an Add-on") }
        case .reading: String(localized: "Reading Add-on")
        case .review(let addon): store.isInstalled(addon) ? String(localized: "Update Add-on") : String(localized: "Install Add-on")
        case .done: String(localized: "Installed")
        case .failed: String(localized: "Couldn't Add It")
        }
    }

    private func start() {
        switch request {
        case .address(let text):
            address = text
            if text.isEmpty { addressFocused = true } else { read() }
        case .addon(let addon):
            step = .review(addon)
        case .reconfigure:
            addressFocused = true
        }
    }

    private func read() {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !text.contains("://") { text = "https://" + text }  // "torrentio.strem.fun" typed by hand
        step = .reading
        Task {
            do { step = .review(try await store.fetchAddon(at: text)) }
            catch let error as AddonError { step = .failed(error) }
            catch { step = .failed(AddonError(title: "Couldn't read this add-on", detail: error.localizedDescription)) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .address: addressStep
        case .reading: readingStep
        case .review(let addon): reviewStep(addon)
        case .done(let addon): doneStep(addon)
        case .failed(let error): failedStep(error)
        }
    }

    // Step 1: where is it?
    private var addressStep: some View {
        VStack(spacing: 20) {
            Image(systemName: "puzzlepiece.extension")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(.tint)
                .symbolEffect(.pulse, options: .nonRepeating)
                .padding(.top, 8)
            VStack(spacing: 6) {
                if case .reconfigure(let addon) = request {
                    Text("Finish on \(addon.name)'s page").font(.title3.bold())
                    Text("Pick your options there, then copy the install link it gives you and paste it here. \(addon.name) keeps its place in your list.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Paste the add-on's link").font(.title3.bold())
                    Text("Add-on sites give an install link that ends in manifest.json or starts with stremio://. You'll see what it adds before anything is installed.")
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("https://example.com/manifest.json", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .focused($addressFocused)
                    .submitLabel(.go)
                    .onSubmit(read)
                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first { address = first; read() }
                }
                .labelStyle(.iconOnly)
                .maclcGlassButton()
                .buttonBorderShape(.capsule)
            }

            if case .reconfigure(let addon) = request, let url = addon.configureURL {
                Button { openURL(url) } label: {
                    Label("Open \(addon.name)'s Page Again", systemImage: "safari")
                }
                .buttonStyle(.borderless)
            }

            Button(action: read) {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .maclcGlassButton(prominent: true)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var readingStep: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large).padding(.top, 40)
            Text("Reading the add-on…").font(.headline)
            if let host = URL(string: address)?.host() {
                Text(host).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    // Step 2: what is it, who runs it?
    private func reviewStep(_ addon: AddonInfo) -> some View {
        let installedCopy = store.installed.first { $0.id == addon.id }
        let isSame = installedCopy?.transportURL == addon.transportURL
        return VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                MacLCAddonLogo(addon: addon, size: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(addon.name).font(.title2.bold())
                    Text("Version \(addon.version)").font(.subheadline).foregroundStyle(.secondary)
                    Label(addon.host, systemImage: addon.transportURL.hasPrefix("https:") ? "lock.fill" : "lock.open")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if let summary = addon.summary, !summary.isEmpty {
                Text(summary).font(.body).fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("What it adds").font(.headline)
                ForEach(addon.capabilities, id: \.label) { capability in
                    Label(capability.label, systemImage: capability.symbol)
                }
                if !addon.types.isEmpty {
                    Label(addon.types.map(AddonInfo.label(forType:)).joined(separator: ", "), systemImage: "rectangle.stack")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))

            if addon.requiresConfiguration {
                Label("This add-on needs setup on its own page before it works.", systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            }
            Label("Add-ons are made by other people. MacLC asks \(addon.host) for titles and streams; it doesn't check what that server offers.",
                  systemImage: "hand.raised")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                withAnimation(.snappy) {
                    store.install(addon)
                    step = .done(addon)
                }
            } label: {
                Text(installedCopy == nil ? "Install" : isSame ? "Installed" : "Update")
                    .frame(maxWidth: .infinity)
            }
            .maclcGlassButton(prominent: true)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(isSame)
        }
    }

    // Step 3: it worked, here's what changes.
    private func doneStep(_ addon: AddonInfo) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, options: .nonRepeating)
                .padding(.top, 12)
            Text("\(addon.name) is ready").font(.title2.bold())
            Text(nextStep(for: addon))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                if addon.requiresConfiguration || addon.configureURL != nil, let url = addon.configureURL {
                    Button {
                        openURL(url)
                        dismiss()
                    } label: {
                        Label("Configure \(addon.name)", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                    }
                    .maclcGlassButton(prominent: addon.requiresConfiguration)
                    .controlSize(.large)
                }
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .maclcGlassButton(prominent: !addon.requiresConfiguration)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.success, trigger: addon.id)
    }

    private func nextStep(for addon: AddonInfo) -> String {
        if addon.requiresConfiguration { return String(localized: "Set it up on its page to start using it.") }
        if addon.providesStreams { return String(localized: "Pick a movie or an episode and its streams appear in the list.") }
        if addon.providesCatalogs { return String(localized: "Its catalogs now show up with your movies and shows.") }
        return String(localized: "It's now in your installed add-ons.")
    }

    private func failedStep(_ error: AddonError) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.orange)
                .padding(.top, 12)
            Text(error.title).font(.title3.bold()).multilineTextAlignment(.center)
            Text(error.detail)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { step = .address; addressFocused = true } label: {
                    Text("Edit Address").frame(maxWidth: .infinity)
                }
                .maclcGlassButton()
                Button(action: read) { Text("Try Again").frame(maxWidth: .infinity) }
                    .maclcGlassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.isEmpty)
            }
            .controlSize(.large)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview("Add-ons") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack { MacLCAddonsView().navigationTitle("Add-ons") }
        .maclcEnvironment(app)
}
