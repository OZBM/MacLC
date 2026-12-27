/*****************************************************************************
 * MacLCSettingsView.swift: shared settings screen for macOS, iOS and visionOS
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

/* Replaces MacLCSettingsWindowController, MacLCSettingsPane, MacLCSettingsRow,
 * all nine MacLC*SettingsViewController panes, VLCSimplePrefsController,
 * VLCSimplePrefsWindow, VLCPrefs, VLCConfigControl, UI/SimplePreferences.xib,
 * and UI/Preferences.xib.
 * Renders SettingsStore.sections generically with search, an advanced-options
 * toggle, live HDR display telemetry (when wired), media library folder
 * management, and Reset All confirmation. */

import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

// MARK: - Live HDR Telemetry Store (wire into MacLCAppModel)

/// Snapshot of display EDR capability, active video engine, and current stream
/// tone-mapping shown at the top of the HDR settings section.
public struct HDRTelemetrySnapshot: Hashable, Sendable {
    public var displayName: String
    public var supportsHDR: Bool
    public var currentHeadroom: Double
    public var maxHeadroom: Double
    public var activeEngine: String
    public var playbackStatus: String

    public init(displayName: String,
                supportsHDR: Bool,
                currentHeadroom: Double,
                maxHeadroom: Double,
                activeEngine: String,
                playbackStatus: String) {
        self.displayName = displayName
        self.supportsHDR = supportsHDR
        self.currentHeadroom = currentHeadroom
        self.maxHeadroom = maxHeadroom
        self.activeEngine = activeEngine
        self.playbackStatus = playbackStatus
    }
}

public protocol HDRTelemetryBackend: AnyObject {
    func attach(_ store: HDRTelemetryStore)
    func refreshTelemetry()
}

@Observable
public final class HDRTelemetryStore {
    public var snapshot: HDRTelemetrySnapshot?

    @ObservationIgnored let backend: any HDRTelemetryBackend

    public init(backend: any HDRTelemetryBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func refresh() { backend.refreshTelemetry() }
}

extension MacLCDemoBackend: HDRTelemetryBackend {
    public func attach(_ store: HDRTelemetryStore) {
        store.snapshot = HDRTelemetrySnapshot(
            displayName: "Liquid Retina XDR Display",
            supportsHDR: true,
            currentHeadroom: 4.0,
            maxHeadroom: 16.0,
            activeEngine: "Metal",
            playbackStatus: "HDR10 (PQ) • Native EDR passthrough"
        )
    }

    public func refreshTelemetry() {}
}

// MARK: - Settings Destination

private nonisolated enum SettingsDestination: Hashable, Sendable {
    case section(String)
    case libraryFolders
}

// MARK: - Root Settings View

public struct MacLCSettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(LibraryStore.self) private var library: LibraryStore?
    @Environment(HDRTelemetryStore.self) private var hdrTelemetry: HDRTelemetryStore?

    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @SceneStorage("MacLCSettingsSelectedSection") private var savedSectionID: String = ""
    @State private var selection: SettingsDestination?
    @State private var searchText = ""
    @State private var showAdvanced = false
    @State private var showResetAllConfirmation = false

    public init() {}

    private var isCompact: Bool {
        #if os(macOS)
        return false
        #else
        return horizontalSizeClass == .compact
        #endif
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sections filtered by the current search query and the Show advanced settings toggle.
    private var visibleSections: [SettingSection] {
        settings.sections.compactMap { section in
            filteredSection(section, includeAdvanced: showAdvanced, query: trimmedQuery)
        }
    }

    /// Whether turning on "Show advanced settings" would uncover matches for the current search.
    private var hasHiddenAdvancedMatches: Bool {
        guard !showAdvanced, !trimmedQuery.isEmpty else { return false }
        return settings.sections.contains { section in
            filteredSection(section, includeAdvanced: true, query: trimmedQuery) != nil
        }
    }

    private var showsLibraryFoldersItem: Bool {
        guard library != nil else { return false }
        guard !trimmedQuery.isEmpty else { return true }
        return String(localized: "Media library folders").localizedCaseInsensitiveContains(trimmedQuery)
            || "watched directories rescan".localizedCaseInsensitiveContains(trimmedQuery)
    }

    public var body: some View {
        Group {
            if isCompact {
                compactLayout
            } else {
                regularLayout
            }
        }
        .navigationTitle("Settings")
        .searchable(text: $searchText, prompt: "Search settings")
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Toggle(isOn: $showAdvanced) {
                    Label("Show advanced settings", systemImage: "slider.horizontal.3")
                }
                .help("Show advanced settings")

                Button("Reset All", role: .destructive) {
                    showResetAllConfirmation = true
                }
            }
        }
        .confirmationDialog("Reset all settings?",
                            isPresented: $showResetAllConfirmation,
                            titleVisibility: .visible) {
            Button("Reset All Settings", role: .destructive) {
                settings.resetAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All preferences will be restored to their default values. Your media library will not be affected.")
        }
        .onAppear { ensureValidSelection() }
        .onChange(of: visibleSections.map(\.id)) { ensureValidSelection() }
        .onChange(of: selection) {
            if case .section(let id) = selection {
                savedSectionID = id
            }
        }
    }

    // MARK: - Compact Layout (iPhone / Narrow Split View)

    private var compactLayout: some View {
        Group {
            if visibleSections.isEmpty && !showsLibraryFoldersItem {
                emptySearchView
            } else {
                List {
                    Section {
                        ForEach(visibleSections) { section in
                            NavigationLink(value: SettingsDestination.section(section.id)) {
                                Label(section.title, systemImage: section.symbol)
                            }
                        }
                        if showsLibraryFoldersItem {
                            NavigationLink(value: SettingsDestination.libraryFolders) {
                                Label("Media library", systemImage: "folder")
                            }
                        }
                    }

                    Section {
                        Toggle("Show advanced settings", isOn: $showAdvanced)
                    }

                    Section {
                        Button("Reset All Settings…", role: .destructive) {
                            showResetAllConfirmation = true
                        }
                    }
                }
                .navigationDestination(for: SettingsDestination.self) { destination in
                    destinationView(for: destination).maclcPushedScreen()
                }
            }
        }
    }

    // MARK: - Regular Layout (macOS / iPad / visionOS)

    private var regularLayout: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(minWidth: 200, idealWidth: 228, maxWidth: 260)

            Divider()

            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .maclcTabContent(id: selection)
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section("Categories") {
                ForEach(visibleSections) { section in
                    Label(section.title, systemImage: section.symbol)
                        .tag(SettingsDestination.section(section.id))
                }
                if showsLibraryFoldersItem {
                    Label("Media library", systemImage: "folder")
                        .tag(SettingsDestination.libraryFolders)
                }
            }

            Section {
                Toggle("Show advanced settings", isOn: $showAdvanced)
            }
        }
        #if os(macOS)
        .listStyle(.sidebar)
        #endif
    }

    @ViewBuilder
    private var detailPane: some View {
        if visibleSections.isEmpty && !showsLibraryFoldersItem {
            emptySearchView
        } else if let selection {
            destinationView(for: selection)
        } else if let first = visibleSections.first {
            destinationView(for: .section(first.id))
        } else if showsLibraryFoldersItem {
            destinationView(for: .libraryFolders)
        } else {
            ContentUnavailableView("Select a category", systemImage: "gearshape")
        }
    }

    @ViewBuilder
    private func destinationView(for destination: SettingsDestination) -> some View {
        switch destination {
        case .section(let id):
            if let section = visibleSections.first(where: { $0.id == id }) {
                let original = settings.sections.first(where: { $0.id == id }) ?? section
                MacLCSettingsSectionView(
                    section: section,
                    hasHiddenAdvanced: !showAdvanced && sectionHasAdvanced(original),
                    showAdvanced: $showAdvanced,
                    hdrTelemetry: hdrTelemetry,
                    searchQuery: trimmedQuery
                )
            } else {
                ContentUnavailableView("No matching settings", systemImage: "magnifyingglass")
            }
        case .libraryFolders:
            if let library {
                MacLCLibraryFoldersSettingsView(library: library)
            } else {
                ContentUnavailableView("Media library unavailable", systemImage: "folder")
            }
        }
    }

    private var emptySearchView: some View {
        Group {
            if trimmedQuery.isEmpty {
                ContentUnavailableView("No settings available", systemImage: "gearshape")
            } else {
                ContentUnavailableView {
                    Label("No matching settings", systemImage: "magnifyingglass")
                } description: {
                    if hasHiddenAdvancedMatches {
                        Text("No basic settings match \"\(trimmedQuery)\", but matching advanced settings exist.")
                    } else {
                        Text("No settings match \"\(trimmedQuery)\".")
                    }
                } actions: {
                    if hasHiddenAdvancedMatches {
                        Button("Show Advanced Settings") {
                            showAdvanced = true
                        }
                        .maclcGlassButton(prominent: true)
                    }
                }
            }
        }
    }

    // MARK: - Filtering & Selection Helpers

    private func ensureValidSelection() {
        guard !isCompact else { return }
        if let selection {
            switch selection {
            case .section(let id) where visibleSections.contains(where: { $0.id == id }):
                return
            case .libraryFolders where showsLibraryFoldersItem:
                return
            default:
                break
            }
        }
        if !savedSectionID.isEmpty, visibleSections.contains(where: { $0.id == savedSectionID }) {
            selection = .section(savedSectionID)
        } else if let first = visibleSections.first {
            selection = .section(first.id)
        } else if showsLibraryFoldersItem {
            selection = .libraryFolders
        } else {
            selection = nil
        }
    }

    private func sectionHasAdvanced(_ section: SettingSection) -> Bool {
        section.groups.contains { group in
            group.settings.contains(where: \.isAdvanced)
        }
    }

    private func filteredSection(_ section: SettingSection,
                                 includeAdvanced: Bool,
                                 query: String) -> SettingSection? {
        let sectionTitleMatches = !query.isEmpty && section.title.localizedCaseInsensitiveContains(query)
        let filteredGroups: [SettingSection.Group] = section.groups.compactMap { group in
            let visibleInGroup = group.settings.filter { includeAdvanced || !$0.isAdvanced }
            guard !visibleInGroup.isEmpty else { return nil }
            if query.isEmpty || sectionTitleMatches {
                return SettingSection.Group(title: group.title, settings: visibleInGroup)
            }
            let groupTitleMatches = group.title?.localizedCaseInsensitiveContains(query) ?? false
            let matched = visibleInGroup.filter { setting in
                groupTitleMatches
                    || setting.title.localizedCaseInsensitiveContains(query)
                    || (setting.help?.localizedCaseInsensitiveContains(query) ?? false)
                    || setting.id.localizedCaseInsensitiveContains(query)
            }
            return matched.isEmpty ? nil : SettingSection.Group(title: group.title, settings: matched)
        }
        let matchesLibraryLocation = section.id == "general"
            && !query.isEmpty
            && String(localized: "Library Location").localizedCaseInsensitiveContains(query)
        guard !filteredGroups.isEmpty || matchesLibraryLocation else { return nil }
        return SettingSection(id: section.id, title: section.title, symbol: section.symbol, groups: filteredGroups)
    }
}

// MARK: - Section Form View

private struct MacLCSettingsSectionView: View {
    let section: SettingSection
    let hasHiddenAdvanced: Bool
    @Binding var showAdvanced: Bool
    let hdrTelemetry: HDRTelemetryStore?
    var searchQuery: String = ""

    /// Sections whose settings are exclusively keyboard shortcuts render directly
    /// with MacLCHotkeysView so actions and shortcuts are immediately accessible.
    private var isHotkeysOnlySection: Bool {
        let all = section.groups.flatMap(\.settings)
        return !all.isEmpty && all.allSatisfy { $0.kind == .hotkey }
    }

    var body: some View {
        Group {
            if isHotkeysOnlySection {
                MacLCHotkeysView(groups: section.groups, title: section.title, embedded: true)
            } else {
                Form {
                    if section.id == "general",
                       searchQuery.isEmpty
                           || section.title.localizedCaseInsensitiveContains(searchQuery)
                           || String(localized: "Library Location").localizedCaseInsensitiveContains(searchQuery) {
                        MacLCLibraryLocationSettingsSection()
                    }

                    if section.id == "video-hdr", let snapshot = hdrTelemetry?.snapshot {
                        hdrStatusSection(snapshot)
                    }

                    ForEach(Array(section.groups.enumerated()), id: \.offset) { _, group in
                        let sectionFooterHelp: String? = group.settings.count == 1 ? group.settings.first?.help : nil
                        Section {
                            ForEach(group.settings) { descriptor in
                                MacLCSettingDescriptorRow(
                                    descriptor: descriptor,
                                    showsInlineHelp: sectionFooterHelp == nil
                                )
                            }
                        } header: {
                            if let title = group.title {
                                Text(title)
                            }
                        } footer: {
                            if let footerHelp = sectionFooterHelp, !footerHelp.isEmpty {
                                Text(footerHelp)
                            }
                        }
                    }

                    if hasHiddenAdvanced {
                        Section {
                            Toggle("Show advanced settings", isOn: $showAdvanced)
                        } footer: {
                            Text("Additional low-level options in \(section.title) are currently hidden.")
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .navigationTitle(section.title)
        .onAppear {
            if section.id == "video-hdr" {
                hdrTelemetry?.refresh()
            }
        }
    }

    private func hdrStatusSection(_ snapshot: HDRTelemetrySnapshot) -> some View {
        let currentNits = Int((snapshot.currentHeadroom * 100.0).rounded())
        let maxNits = Int((snapshot.maxHeadroom * 100.0).rounded())
        let capability = snapshot.supportsHDR ? "HDR / EDR supported" : "SDR only"

        return Section("Display and engine status") {
            LabeledContent("Connected display", value: "\(snapshot.displayName) • \(capability)")
            LabeledContent("EDR headroom") {
                Text("\(snapshot.currentHeadroom, format: .number.precision(.fractionLength(1)))x (~\(currentNits) nits) / max \(snapshot.maxHeadroom, format: .number.precision(.fractionLength(1)))x (~\(maxNits) nits)")
                    .monospacedDigit()
            }
            LabeledContent("Active video engine", value: snapshot.activeEngine)
            LabeledContent("Playback stream", value: snapshot.playbackStatus)
        }
    }
}

private struct MacLCLibraryLocationSettingsSection: View {
    @Environment(LibraryStore.self) private var library: LibraryStore?
    private var location = MacLCLibraryLocation.shared

    @State private var isChoosingFolder = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Library Location")
                    if let url = location.url {
                        let folderName = url.lastPathComponent.isEmpty
                            ? url.path(percentEncoded: false)
                            : url.lastPathComponent
                        Text(folderName)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(url.path(percentEncoded: false))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("Not set")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                #if os(macOS)
                Button("Show in Finder") {
                    if let url = location.url {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                .disabled(location.url == nil)
                #endif

                Button("Change…") {
                    isChoosingFolder = true
                }
            }
            .padding(.vertical, 2)
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do {
                    try MacLCLibraryLocation.shared.choose(url)
                    library?.addFolder(url)
                } catch {
                    errorMessage = error.localizedDescription
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .alert(
            "Couldn’t Set Library Folder",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            if let errorMessage {
                Text(errorMessage)
            }
        }
    }
}

// MARK: - Generic Setting Descriptor Row

private struct MacLCSettingDescriptorRow: View {
    @Environment(SettingsStore.self) private var settings
    let descriptor: SettingDescriptor
    var showsInlineHelp = true

    @State private var isChoosingFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            controlView
            if showsInlineHelp, let help = descriptor.help, !help.isEmpty {
                Text(help)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var controlView: some View {
        switch descriptor.kind {
        case .toggle:
            Toggle(descriptor.title, isOn: boolBinding)

        case .integer(let range, let step):
            integerControl(range: range, step: step)

        case .decimal(let range, let step):
            decimalControl(range: range, step: step)

        case .text:
            textControl

        case .choice(let choices):
            choiceControl(choices: choices)

        case .path:
            pathControl

        case .hotkey:
            hotkeyControl
        }
    }

    // MARK: Controls

    @ViewBuilder
    private func integerControl(range: ClosedRange<Int>, step: Int) -> some View {
        let safeStep = max(step, 1)
        let steps = (range.upperBound - range.lowerBound) / safeStep
        let useSlider = (safeStep == 1 && steps >= 50) || (steps >= 15 && range.upperBound <= 200 && range.lowerBound == 0)

        if useSlider {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(descriptor.title)
                    Spacer()
                    Text("\(intValue(in: range))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(intValue(in: range)) },
                        set: { settings.setValue(.int(Int($0.rounded())), for: descriptor.id) }
                    ),
                    in: Double(range.lowerBound)...Double(range.upperBound),
                    step: Double(safeStep)
                )
                .accessibilityLabel(descriptor.title)
                .accessibilityValue("\(intValue(in: range))")
            }
        } else {
            Stepper(
                value: Binding(
                    get: { intValue(in: range) },
                    set: { settings.setValue(.int($0), for: descriptor.id) }
                ),
                in: range,
                step: safeStep
            ) {
                HStack {
                    Text(descriptor.title)
                    Spacer()
                    Text("\(intValue(in: range))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func decimalControl(range: ClosedRange<Double>, step: Double) -> some View {
        let safeStep = step > 0 ? step : 0.1
        let steps = Int(((range.upperBound - range.lowerBound) / safeStep).rounded())
        let precision = safeStep < 0.1 ? 2 : 1
        let current = doubleValue(in: range)
        let formatted = current.formatted(.number.precision(.fractionLength(precision)))

        if steps <= 20 {
            Stepper(
                value: Binding(
                    get: { doubleValue(in: range) },
                    set: { settings.setValue(.double($0), for: descriptor.id) }
                ),
                in: range,
                step: safeStep
            ) {
                HStack {
                    Text(descriptor.title)
                    Spacer()
                    Text(formatted)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(descriptor.title)
                    Spacer()
                    Text(formatted)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { doubleValue(in: range) },
                        set: { settings.setValue(.double($0), for: descriptor.id) }
                    ),
                    in: range,
                    step: safeStep
                )
                .accessibilityLabel(descriptor.title)
                .accessibilityValue(formatted)
            }
        }
    }

    private var textControl: some View {
        let isPassword = descriptor.id.localizedCaseInsensitiveContains("password")
        return LabeledContent(descriptor.title) {
            if isPassword {
                SecureField(descriptor.title, text: stringBinding, prompt: Text("Not set"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 260)
            } else {
                TextField(descriptor.title, text: stringBinding, prompt: Text("Default"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 260)
            }
        }
    }

    private func choiceControl(choices: [SettingDescriptor.Choice]) -> some View {
        Picker(descriptor.title, selection: choiceBinding(choices: choices)) {
            ForEach(choices, id: \.value) { choice in
                Text(choice.label).tag(choice.value)
            }
        }
    }

    private var pathControl: some View {
        let currentPath = stringValue
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(descriptor.title)
                Text(currentPath.isEmpty ? "Default" : currentPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if !currentPath.isEmpty {
                Button {
                    settings.setValue(.string(""), for: descriptor.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .maclcHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(descriptor.title)")
            }
            Button("Choose…") {
                isChoosingFolder = true
            }
            .fileImporter(isPresented: $isChoosingFolder,
                          allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result {
                    settings.setValue(.string(url.path(percentEncoded: false)), for: descriptor.id)
                }
            }
        }
    }

    private var hotkeyControl: some View {
        let raw = stringValue
        let display = MacLCShortcutFormatter.displayString(for: raw)
        return NavigationLink {
            MacLCHotkeysView(descriptors: [descriptor], title: descriptor.title).maclcPushedScreen()
        } label: {
            HStack {
                Text(descriptor.title)
                Spacer()
                Text(display)
                    .font(.callout.monospaced())
                    .foregroundStyle(raw.isEmpty ? .tertiary : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
    }

    // MARK: Value Conversion Helpers

    private var effectiveValue: SettingValue? {
        settings.value(for: descriptor.id) ?? MacLCSettingsCatalog.defaultValues[descriptor.id]
    }

    private var boolBinding: Binding<Bool> {
        Binding(
            get: {
                switch effectiveValue {
                case .bool(let b): return b
                case .int(let i): return i != 0
                case .string(let s): return s == "1" || s.lowercased() == "true"
                default: return false
                }
            },
            set: { settings.setValue(.bool($0), for: descriptor.id) }
        )
    }

    private func intValue(in range: ClosedRange<Int>) -> Int {
        let raw: Int = switch effectiveValue {
        case .int(let i): i
        case .double(let d): Int(d.rounded())
        case .string(let s): Int(s) ?? range.lowerBound
        default: range.lowerBound
        }
        return min(max(raw, range.lowerBound), range.upperBound)
    }

    private func doubleValue(in range: ClosedRange<Double>) -> Double {
        let raw: Double = switch effectiveValue {
        case .double(let d): d
        case .int(let i): Double(i)
        case .string(let s): Double(s) ?? range.lowerBound
        default: range.lowerBound
        }
        return min(max(raw, range.lowerBound), range.upperBound)
    }

    private var stringValue: String {
        switch effectiveValue {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .bool(let b): return b ? "1" : "0"
        case nil: return ""
        }
    }

    private var stringBinding: Binding<String> {
        Binding(
            get: { stringValue },
            set: { settings.setValue(.string($0), for: descriptor.id) }
        )
    }

    private func choiceBinding(choices: [SettingDescriptor.Choice]) -> Binding<String> {
        Binding(
            get: {
                let current = stringValue
                if choices.contains(where: { $0.value == current }) {
                    return current
                }
                return choices.first?.value ?? ""
            },
            set: { settings.setValue(.string($0), for: descriptor.id) }
        )
    }
}

// MARK: - Media Library Folders Settings (replaces SimplePreferences Media Library tab)

private struct MacLCLibraryFoldersSettingsView: View {
    var library: LibraryStore

    @State private var isImportingFolder = false
    @State private var folderToRemove: URL?

    var body: some View {
        Form {
            Section {
                if library.folders.isEmpty {
                    ContentUnavailableView("No library folders",
                                           systemImage: "folder.badge.plus",
                                           description: Text("Add folders to index your videos and music."))
                } else {
                    ForEach(library.folders, id: \.self) { folder in
                        HStack(spacing: 10) {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(folder.lastPathComponent.isEmpty ? folder.path(percentEncoded: false) : folder.lastPathComponent)
                                Text(folder.path(percentEncoded: false))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            if library.isScanning {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Button(role: .destructive) {
                                folderToRemove = folder
                            } label: {
                                Image(systemName: "minus.circle")
                                    .maclcHitTarget()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(folder.lastPathComponent)")
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Remove", role: .destructive) {
                                folderToRemove = folder
                            }
                        }
                        .contextMenu {
                            Button("Remove Folder", role: .destructive) {
                                folderToRemove = folder
                            }
                        }
                    }
                }
            } header: {
                Text("Watched folders")
            } footer: {
                Text("MacLC indexes media in these folders on this device and never uploads your files.")
            }

            Section {
                Button {
                    isImportingFolder = true
                } label: {
                    Label("Add Folder…", systemImage: "folder.badge.plus")
                }

                Button {
                    library.refresh()
                } label: {
                    Label("Rescan Folders", systemImage: "arrow.clockwise")
                }
                .disabled(library.isScanning)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Media library")
        .fileImporter(isPresented: $isImportingFolder,
                      allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                library.addFolder(url)
            }
        }
        .confirmationDialog("Remove folder from library?",
                            isPresented: Binding(
                                get: { folderToRemove != nil },
                                set: { if !$0 { folderToRemove = nil } }
                            ),
                            titleVisibility: .visible) {
            Button("Remove Folder", role: .destructive) {
                if let folderToRemove {
                    library.removeFolder(folderToRemove)
                }
                folderToRemove = nil
            }
            Button("Cancel", role: .cancel) {
                folderToRemove = nil
            }
        } message: {
            if let folderToRemove {
                Text("\"\(folderToRemove.lastPathComponent)\" will no longer be scanned. The files on disk will not be deleted.")
            }
        }
    }
}

// MARK: - Previews

private final class CatalogPreviewSettingsBackend: SettingsBackend {
    private var values: [String: SettingValue] = [:]
    func sections() -> [SettingSection] { MacLCSettingsCatalog.sections }
    func value(for id: String) -> SettingValue? { values[id] }
    func setValue(_ value: SettingValue, for id: String) { values[id] = value }
    func resetAll() { values = [:] }
}

#Preview("Settings") {
    let app = MacLCDemoBackend.makeApp()
    let telemetry = HDRTelemetryStore(backend: MacLCDemoBackend())
    NavigationStack {
        MacLCSettingsView()
    }
    .maclcEnvironment(app)
    .environment(telemetry)
}

#Preview("Full Catalog") {
    let demo = MacLCDemoBackend()
    let catalogBackend = CatalogPreviewSettingsBackend()
    let app = MacLCAppModel(backend: MacLCBackend(
        player: demo,
        queue: demo,
        library: demo,
        browse: demo,
        settings: catalogBackend
    ))
    let telemetry = HDRTelemetryStore(backend: demo)
    NavigationStack {
        MacLCSettingsView()
    }
    .maclcEnvironment(app)
    .environment(telemetry)
}
