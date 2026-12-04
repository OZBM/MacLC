/*****************************************************************************
 * MacLCMessagesView.swift: live debug messages and log viewer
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

/* Replaces windows/logging/VLCLogWindowController.h/.m,
 * windows/logging/VLCLogMessage.h/.m and UI/LogMessageWindow.xib. Displays
 * core diagnostic messages filtered by verbosity and search query, with
 * detail inspection, clipboard copy and plain-text export. */

import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Models

/// Verbosity level for diagnostic log entries (lower raw values are more severe).
public enum LogVerbosity: Int, CaseIterable, Identifiable, Comparable, Sendable {
    case error = 0
    case warning = 1
    case info = 2
    case debug = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .error: "Error"
        case .warning: "Warning"
        case .info: "Info"
        case .debug: "Debug"
        }
    }

    public var rawLabel: String {
        title.lowercased()
    }

    public var symbol: String {
        switch self {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        case .debug: "ladybug.fill"
        }
    }

    public var tint: Color {
        switch self {
        case .error: .red
        case .warning: .orange
        case .info: .blue
        case .debug: .secondary
        }
    }

    public static func < (lhs: LogVerbosity, rhs: LogVerbosity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// One diagnostic message emitted by the playback engine.
public struct LogEntry: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var level: LogVerbosity
    public var component: String
    public var message: String
    public var function: String?
    public var location: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: LogVerbosity,
        component: String,
        message: String,
        function: String? = nil,
        location: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.component = component
        self.message = message
        self.function = function
        self.location = location
    }

    /// Matches the exported plain-text format of VLCLogMessage.fullMessage.
    public var fullMessage: String {
        "\(component) \(level.rawLabel): \(message)"
    }
}

// MARK: - Backend & Store

public protocol MessagesBackend: AnyObject {
    func attach(_ store: MessagesStore)
    func startLogging()
    func stopLogging()
    func refreshMessages()
    func clearMessages()
}

@Observable
public final class MessagesStore {
    /// The newest 10,000 messages.
    public var entries: [LogEntry] = [] {
        didSet { if entries.count > 10_000 { entries.removeFirst(entries.count - 10_000) } }
    }
    public var isLogging = false

    @ObservationIgnored let backend: any MessagesBackend

    public init(backend: any MessagesBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func startLogging() {
        isLogging = true
        backend.startLogging()
    }

    public func stopLogging() {
        isLogging = false
        backend.stopLogging()
    }

    public func refresh() {
        backend.refreshMessages()
    }

    public func clear() {
        backend.clearMessages()
    }

    public func formattedLog(for entries: [LogEntry]) -> String {
        entries.map(\.fullMessage).joined(separator: "\r\n")
    }
}

// MARK: - Export Document

private nonisolated struct MacLCLogDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let decoded = String(data: data, encoding: .utf8) {
            text = decoded
        } else {
            text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

// MARK: - View

public struct MacLCMessagesView: View {
    @Environment(MessagesStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var maxVerbosity: LogVerbosity = .debug
    @State private var searchText = ""
    @State private var selection: Set<LogEntry.ID> = []
    @State private var inspectedEntry: LogEntry?
    @State private var showDetails = false
    @State private var exporting = false
    @State private var exportDocument = MacLCLogDocument(text: "")
    @State private var exportError: String?

    public init() {}

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    /// The visible rows, refiltered only when the log or the filter changes
    /// (with Debug logging the log grows by hundreds of lines a second).
    @State private var filteredEntries: [LogEntry] = []

    private struct FilterKey: Equatable {
        var count: Int
        var last: UUID?
        var level: LogVerbosity
        var query: String
    }

    private var computedEntries: [LogEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.entries.filter { entry in
            guard entry.level <= maxVerbosity else { return false }
            guard !query.isEmpty else { return true }
            return entry.component.localizedStandardContains(query)
                || entry.message.localizedStandardContains(query)
                || (entry.function?.localizedStandardContains(query) ?? false)
                || (entry.location?.localizedStandardContains(query) ?? false)
        }
    }

    private var selectedEntries: [LogEntry] {
        filteredEntries.filter { selection.contains($0.id) }
    }

    private var detailEntry: LogEntry? {
        if let inspectedEntry, filteredEntries.contains(where: { $0.id == inspectedEntry.id }) {
            return inspectedEntry
        }
        return selectedEntries.first
    }

    private var exportErrorPresented: Binding<Bool> {
        Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )
    }

    public var body: some View {
        Group {
            if filteredEntries.isEmpty {
                if !searchText.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ContentUnavailableView(
                        "No messages",
                        systemImage: "text.alignleft",
                        description: Text("Diagnostic messages appear here as media plays.")
                    )
                }
            } else if isCompact {
                compactList
            } else {
                wideTable
            }
        }
        .navigationTitle("Messages")
        .searchable(text: $searchText, prompt: "Filter messages")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Verbosity", selection: $maxVerbosity) {
                    ForEach(LogVerbosity.allCases) { level in
                        Label(level.title, systemImage: level.symbol).tag(level)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Verbosity filter")

                Button {
                    showDetails.toggle()
                } label: {
                    Label("Details", systemImage: "sidebar.right")
                }
                .help("Show or hide message details")

                Menu {
                    Button {
                        copyLog()
                    } label: {
                        Label(selectedEntries.isEmpty ? "Copy visible log" : "Copy selected", systemImage: "doc.on.doc")
                    }
                    .disabled(filteredEntries.isEmpty)
                    .keyboardShortcut("c", modifiers: [.command, .shift])

                    Button {
                        exportDocument = MacLCLogDocument(text: store.formattedLog(for: filteredEntries))
                        exporting = true
                    } label: {
                        Label("Save log…", systemImage: "square.and.arrow.down")
                    }
                    .disabled(filteredEntries.isEmpty)
                    .keyboardShortcut("s", modifiers: .command)

                    Divider()

                    Button {
                        store.refresh()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)

                    Button(role: .destructive) {
                        store.clear()
                        selection.removeAll()
                        inspectedEntry = nil
                    } label: {
                        Label("Clear log", systemImage: "trash")
                    }
                    .disabled(store.entries.isEmpty)
                    .keyboardShortcut("k", modifiers: .command)
                } label: {
                    Label("Actions", systemImage: "ellipsis.circle")
                }
            }
        }
        .task(id: FilterKey(count: store.entries.count, last: store.entries.last?.id,
                            level: maxVerbosity, query: searchText)) {
            filteredEntries = computedEntries
        }
        .onChange(of: selection) { inspectedEntry = nil }
        .onChange(of: showDetails) { if !showDetails { inspectedEntry = nil } }
        .maclcInspector(isPresented: $showDetails) {
            detailInspector
        }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: .plainText,
            defaultFilename: "MacLC Debug Log"
        ) { result in
            if case .failure(let error) = result {
                exportError = error.localizedDescription
            }
        }
        .alert("Could not save log", isPresented: exportErrorPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "The log file could not be written.")
        }
        .onAppear {
            store.startLogging()
        }
        .onDisappear {
            store.stopLogging()
        }
        #if os(macOS)
        .frame(minWidth: 540, idealWidth: 720, minHeight: 360, idealHeight: 500)
        #endif
    }

    private var wideTable: some View {
        Table(filteredEntries, selection: $selection) {
            TableColumn("Level") { entry in
                Label(entry.level.title, systemImage: entry.level.symbol)
                    .foregroundStyle(entry.level.tint)
            }
            .width(min: 76, ideal: 90, max: 110)

            TableColumn("Component") { entry in
                Text(entry.component)
                    .font(.callout.monospaced())
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 120, max: 180)

            TableColumn("Message") { entry in
                Text(entry.message)
                    .lineLimit(2)
            }
        }
        .contextMenu(forSelectionType: LogEntry.ID.self) { ids in
            let chosen = filteredEntries.filter { ids.contains($0.id) }
            if let first = chosen.first, chosen.count == 1 {
                Button {
                    inspectedEntry = first
                    showDetails = true
                } label: {
                    Label("Show details", systemImage: "info.circle")
                }
            }
            if !chosen.isEmpty {
                Button {
                    copyToPasteboard(store.formattedLog(for: chosen))
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
            }
        } primaryAction: { ids in
            if let first = filteredEntries.first(where: { ids.contains($0.id) }) {
                inspectedEntry = first
                showDetails = true
            }
        }
    }

    private var compactList: some View {
        List(filteredEntries) { entry in
            Button {
                inspectedEntry = entry
                showDetails = true
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: entry.level.symbol)
                        .foregroundStyle(entry.level.tint)
                        .padding(.top, 2)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(entry.component)
                                .font(.caption.monospaced().weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(entry.timestamp, format: .dateTime.hour().minute().second())
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        Text(entry.message)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    copyToPasteboard(entry.fullMessage)
                } label: {
                    Label("Copy message", systemImage: "doc.on.doc")
                }
                Button {
                    inspectedEntry = entry
                    showDetails = true
                } label: {
                    Label("Show details", systemImage: "info.circle")
                }
            }
        }
    }

    private var detailInspector: some View {
        Group {
            if let entry = detailEntry {
                Form {
                    Section("Summary") {
                        LabeledContent("Level") {
                            Label(entry.level.title, systemImage: entry.level.symbol)
                                .foregroundStyle(entry.level.tint)
                        }
                        LabeledContent("Component", value: entry.component)
                        LabeledContent("Time") {
                            Text(entry.timestamp, format: .dateTime.hour().minute().second())
                                .monospacedDigit()
                        }
                        if let function = entry.function, !function.isEmpty {
                            LabeledContent("Function", value: function)
                        }
                        if let location = entry.location, !location.isEmpty {
                            LabeledContent("Location", value: location)
                        }
                    }
                    Section("Message") {
                        Text(entry.message)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Button {
                            copyToPasteboard(entry.fullMessage)
                        } label: {
                            Label("Copy message", systemImage: "doc.on.doc")
                        }
                        .maclcGlassButton()
                    }
                }
                .formStyle(.grouped)
            } else {
                ContentUnavailableView(
                    "No message selected",
                    systemImage: "info.circle",
                    description: Text("Select a log message to view its component and source details.")
                )
            }
        }
        .navigationTitle("Message details")
        #if !os(macOS)
        .toolbar {
            // The Mac inspector closes from the Details button; a second
            // cancellation item there would fight the window's Done.
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { showDetails = false }
            }
        }
        #endif
    }

    private func copyLog() {
        let targets = selectedEntries.isEmpty ? filteredEntries : selectedEntries
        copyToPasteboard(store.formattedLog(for: targets))
    }

    private func copyToPasteboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - Demo Backend

private final class DemoMessagesState {
    weak var store: MessagesStore?
    var counter = 0
}

private enum DemoMessagesRegistry {
    static let states = NSMapTable<MacLCDemoBackend, DemoMessagesState>.weakToStrongObjects()

    static func state(for backend: MacLCDemoBackend) -> DemoMessagesState {
        if let existing = states.object(forKey: backend) { return existing }
        let created = DemoMessagesState()
        states.setObject(created, forKey: backend)
        return created
    }
}

extension MacLCDemoBackend: MessagesBackend {
    public func attach(_ store: MessagesStore) {
        let state = DemoMessagesRegistry.state(for: self)
        state.store = store
        let now = Date()
        store.entries = [
            LogEntry(timestamp: now.addingTimeInterval(-12), level: .info, component: "main",
                     message: "MacLC playback engine initialized", function: "OpenIntf", location: "macosx.m:142"),
            LogEntry(timestamp: now.addingTimeInterval(-10), level: .debug, component: "mp4",
                     message: "Found 3 tracks (video: HEVC, audio: E-AC-3, subtitle: UTF-8)", function: "Open", location: "mp4.c:618"),
            LogEntry(timestamp: now.addingTimeInterval(-9), level: .info, component: "videotoolbox",
                     message: "Hardware decoding enabled for 3840x2160 HEVC Main 10", function: "StartVideoToolbox", location: "videotoolbox.m:1210"),
            LogEntry(timestamp: now.addingTimeInterval(-8), level: .debug, component: "metal",
                     message: "Display EDR headroom reported at 2.4x (PQ output active)", function: "UpdateDisplay", location: "metal_display.m:304"),
            LogEntry(timestamp: now.addingTimeInterval(-6), level: .info, component: "coreaudio",
                     message: "Audio output opened at 48000 Hz, 6 channels", function: "Start", location: "auhal.c:892"),
            LogEntry(timestamp: now.addingTimeInterval(-4), level: .warning, component: "clock",
                     message: "Input clock drift compensated by 4.2 ms", function: "UpdateClock", location: "clock.c:214"),
            LogEntry(timestamp: now.addingTimeInterval(-2), level: .error, component: "http",
                     message: "Subtitle server timed out after 5000 ms", function: "ReadStream", location: "http.c:411"),
        ]
    }

    public func startLogging() {
        DemoMessagesRegistry.state(for: self).store?.isLogging = true
    }

    public func stopLogging() {
        DemoMessagesRegistry.state(for: self).store?.isLogging = false
    }

    public func refreshMessages() {
        let state = DemoMessagesRegistry.state(for: self)
        state.counter += 1
        state.store?.entries.append(
            LogEntry(level: .debug, component: "main",
                     message: "Log buffer flushed (#\(state.counter))", function: "RefreshLog", location: "log.c:94")
        )
    }

    public func clearMessages() {
        DemoMessagesRegistry.state(for: self).store?.entries.removeAll()
    }
}

#Preview("Messages") {
    let app = MacLCDemoBackend.makeApp()
    let messages = MessagesStore(backend: MacLCDemoBackend())
    NavigationStack {
        MacLCMessagesView()
    }
    .maclcEnvironment(app)
    .environment(messages)
}
