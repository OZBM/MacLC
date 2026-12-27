/*****************************************************************************
 * MacLCErrorsView.swift: playback errors and warnings panel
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

/* Replaces windows/VLCErrorWindowController.h/.m and UI/ErrorPanel.xib.
 * Presents runtime playback errors and warnings with severity icons,
 * selectable details, copy support and one-tap clearing. */

import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Models

/// Severity for entries shown in the Errors and Warnings panel.
public enum ErrorSeverity: String, CaseIterable, Identifiable, Sendable {
    case error = "Error"
    case warning = "Warning"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    public var tint: Color {
        switch self {
        case .error: .red
        case .warning: .orange
        }
    }
}

/// One error or warning reported to the user during playback or browsing.
public struct ErrorEntry: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var message: String
    public var severity: ErrorSeverity
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        title: String,
        message: String,
        severity: ErrorSeverity = .error,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.severity = severity
        self.timestamp = timestamp
    }

    public var formatted: String {
        "[\(severity.rawValue)] \(title)\n\(message)"
    }
}

// MARK: - Backend & Store

public protocol ErrorsBackend: AnyObject {
    func attach(_ store: ErrorsStore)
    func clearErrors()
    func dismissError(id: ErrorEntry.ID)
}

@Observable
public final class ErrorsStore {
    public var entries: [ErrorEntry] = []

    @ObservationIgnored let backend: any ErrorsBackend

    public init(backend: any ErrorsBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func clear() {
        backend.clearErrors()
    }

    public func dismiss(id: ErrorEntry.ID) {
        backend.dismissError(id: id)
    }
}

// MARK: - View

public struct MacLCErrorsView: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case errors = "Errors"
        case warnings = "Warnings"
        var id: String { rawValue }
    }

    @Environment(ErrorsStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var filter: Filter = .all

    public init() {}

    private var visibleEntries: [ErrorEntry] {
        switch filter {
        case .all: store.entries
        case .errors: store.entries.filter { $0.severity == .error }
        case .warnings: store.entries.filter { $0.severity == .warning }
        }
    }

    public var body: some View {
        Group {
            if visibleEntries.isEmpty {
                ContentUnavailableView(
                    store.entries.isEmpty ? "No errors or warnings" : "No matching entries",
                    systemImage: "checkmark.circle",
                    description: Text(
                        store.entries.isEmpty
                            ? "Playback problems will appear here."
                            : "Change the filter to see other messages."
                    )
                )
            } else {
                List {
                    ForEach(visibleEntries) { entry in
                        errorRow(entry)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.dismiss(id: entry.id)
                                } label: {
                                    Label("Dismiss", systemImage: "xmark")
                                }
                            }
                            .contextMenu {
                                Button {
                                    copyToPasteboard(entry.formatted)
                                } label: {
                                    Label("Copy", systemImage: "doc.on.doc")
                                }
                                Button(role: .destructive) {
                                    store.dismiss(id: entry.id)
                                } label: {
                                    Label("Dismiss", systemImage: "xmark")
                                }
                            }
                    }
                }
            }
        }
        .navigationTitle("Errors and warnings")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if !store.entries.isEmpty {
                    Picker("Filter", selection: $filter) {
                        ForEach(Filter.allCases) { item in
                            Text(LocalizedStringKey(item.rawValue)).tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityLabel("Filter by severity")

                    Button {
                        let text = visibleEntries.map(\.formatted).joined(separator: "\n\n")
                        copyToPasteboard(text)
                    } label: {
                        Label("Copy all", systemImage: "doc.on.doc")
                    }
                    .disabled(visibleEntries.isEmpty)
                    .keyboardShortcut("c", modifiers: [.command, .shift])

                    Button(role: .destructive) {
                        store.clear()
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                    .keyboardShortcut("k", modifiers: .command)
                    .help("Clear all errors and warnings")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 500, minHeight: 280, idealHeight: 380)
        #endif
    }

    private func errorRow(_ entry: ErrorEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: entry.severity.symbol)
                .font(.title3)
                .foregroundStyle(entry.severity.tint)
                .padding(.top, 2)
                .accessibilityLabel(Text(LocalizedStringKey(entry.severity.rawValue)))

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.title)
                        .font(.headline)
                    Spacer(minLength: 8)
                    Text(entry.timestamp, format: .dateTime.hour().minute().second())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Text(entry.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 4)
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

private final class DemoErrorsState {
    weak var store: ErrorsStore?
}

private enum DemoErrorsRegistry {
    static let states = NSMapTable<MacLCDemoBackend, DemoErrorsState>.weakToStrongObjects()

    static func state(for backend: MacLCDemoBackend) -> DemoErrorsState {
        if let existing = states.object(forKey: backend) { return existing }
        let created = DemoErrorsState()
        states.setObject(created, forKey: backend)
        return created
    }
}

extension MacLCDemoBackend: ErrorsBackend {
    public func attach(_ store: ErrorsStore) {
        let state = DemoErrorsRegistry.state(for: self)
        state.store = store
        let now = Date()
        store.entries = [
            ErrorEntry(
                title: "Your input can't be opened",
                message: "MacLC is unable to open the stream smb://nas.local/Movies/missing.mkv. Check the network connection and try again.",
                severity: .error,
                timestamp: now.addingTimeInterval(-95)
            ),
            ErrorEntry(
                title: "Subtitle encoding fallback",
                message: "Could not detect UTF-8 in captions.srt; fell back to Windows-1252.",
                severity: .warning,
                timestamp: now.addingTimeInterval(-42)
            ),
            ErrorEntry(
                title: "Hardware decoder reset",
                message: "VideoToolbox restarted decoding after a corrupted frame at 00:14:22.",
                severity: .warning,
                timestamp: now.addingTimeInterval(-8)
            ),
        ]
    }

    public func clearErrors() {
        DemoErrorsRegistry.state(for: self).store?.entries.removeAll()
    }

    public func dismissError(id: ErrorEntry.ID) {
        DemoErrorsRegistry.state(for: self).store?.entries.removeAll { $0.id == id }
    }
}

#Preview("Errors and Warnings") {
    let app = MacLCDemoBackend.makeApp()
    let errors = ErrorsStore(backend: MacLCDemoBackend())
    NavigationStack {
        MacLCErrorsView()
    }
    .maclcEnvironment(app)
    .environment(errors)
}
