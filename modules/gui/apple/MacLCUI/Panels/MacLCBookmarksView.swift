/*****************************************************************************
 * MacLCBookmarksView.swift: media playback bookmarks panel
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

/* Replaces panels/VLCBookmarksWindowController.h/.m,
 * panels/bookmarks/VLCBookmark.h/.m,
 * panels/bookmarks/VLCBookmarksTableViewDataSource.h/.m,
 * panels/bookmarks/VLCBookmarksTableViewDelegate.h/.m and UI/Bookmarks.xib.
 * Lists saved timestamps for the current media, adds at the current playback
 * position, renames/edits, deletes, clears, copies and jumps to a bookmark. */

import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Model

/// One saved timestamp inside a media item.
public struct MediaBookmark: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var notes: String
    public var time: Duration

    public init(id: String = UUID().uuidString, name: String, notes: String = "", time: Duration) {
        self.id = id
        self.name = name
        self.notes = notes
        self.time = time
    }
}

// MARK: - Backend & Store

public protocol BookmarksBackend: AnyObject {
    func attach(_ store: BookmarksStore)
    func addBookmark(at time: Duration, name: String, notes: String)
    func updateBookmark(_ bookmark: MediaBookmark)
    func removeBookmarks(ids: Set<MediaBookmark.ID>)
    func clearBookmarks()
    func jump(to bookmark: MediaBookmark)
}

@Observable
public final class BookmarksStore {
    public var bookmarks: [MediaBookmark] = []
    public var mediaTitle: String?

    @ObservationIgnored let backend: any BookmarksBackend

    public init(backend: any BookmarksBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func add(at time: Duration, name: String = "New bookmark", notes: String = "") {
        backend.addBookmark(at: time, name: name, notes: notes)
    }

    public func update(_ bookmark: MediaBookmark) {
        backend.updateBookmark(bookmark)
    }

    public func remove(ids: Set<MediaBookmark.ID>) {
        backend.removeBookmarks(ids: ids)
    }

    public func remove(_ bookmark: MediaBookmark) {
        backend.removeBookmarks(ids: [bookmark.id])
    }

    public func clear() {
        backend.clearBookmarks()
    }

    public func jump(to bookmark: MediaBookmark) {
        backend.jump(to: bookmark)
    }
}

// MARK: - View

public struct MacLCBookmarksView: View {
    @Environment(BookmarksStore.self) private var store
    @Environment(PlayerStore.self) private var player
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var selection: Set<MediaBookmark.ID> = []
    @State private var editingBookmark: MediaBookmark?
    @State private var confirmClear = false

    public init() {}

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var selectedBookmarks: [MediaBookmark] {
        store.bookmarks.filter { selection.contains($0.id) }
    }

    public var body: some View {
        Group {
            if store.bookmarks.isEmpty {
                ContentUnavailableView {
                    Label("No bookmarks", systemImage: "bookmark")
                } description: {
                    Text("Save moments from the current playback position to jump back quickly.")
                } actions: {
                    Button {
                        addAtCurrentTime()
                    } label: {
                        Label("Add bookmark", systemImage: "plus")
                    }
                    .maclcGlassButton(prominent: true)
                }
            } else if isCompact {
                compactList
            } else {
                wideTable
            }
        }
        .navigationTitle("Bookmarks")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    addAtCurrentTime()
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                .help("Add bookmark at current time")

                if !isCompact, let single = selectedBookmarks.first, selectedBookmarks.count == 1 {
                    Button {
                        editingBookmark = single
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                }

                if !selection.isEmpty {
                    Button {
                        copy(selectedBookmarks)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .keyboardShortcut("c", modifiers: .command)

                    Button(role: .destructive) {
                        store.remove(ids: selection)
                        selection.removeAll()
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                    .keyboardShortcut(.delete, modifiers: [])
                }

                if !store.bookmarks.isEmpty {
                    Menu {
                        if let single = selectedBookmarks.first, selectedBookmarks.count == 1 {
                            Button {
                                jump(to: single)
                            } label: {
                                Label("Jump to bookmark", systemImage: "play")
                            }
                            Button {
                                editingBookmark = single
                            } label: {
                                Label("Rename…", systemImage: "pencil")
                            }
                            Divider()
                        }
                        Button {
                            copy(selectedBookmarks.isEmpty ? store.bookmarks : selectedBookmarks)
                        } label: {
                            Label("Copy bookmarks", systemImage: "doc.on.doc")
                        }
                        Divider()
                        Button(role: .destructive) {
                            confirmClear = true
                        } label: {
                            Label("Clear all…", systemImage: "trash")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(item: $editingBookmark) { bookmark in
            NavigationStack {
                BookmarkEditorSheet(bookmark: bookmark) { updated in
                    store.update(updated)
                }
            }
        }
        .confirmationDialog("Clear all bookmarks?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear all", role: .destructive) {
                store.clear()
                selection.removeAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All bookmarks for this media will be removed.")
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 540, minHeight: 300, idealHeight: 380)
        #endif
    }

    private var wideTable: some View {
        Table(store.bookmarks, selection: $selection) {
            TableColumn("Name") { bookmark in
                Button {
                    jump(to: bookmark)
                } label: {
                    Text(bookmark.name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            TableColumn("Description") { bookmark in
                Text(bookmark.notes)
                    .foregroundStyle(bookmark.notes.isEmpty ? .tertiary : .secondary)
                    .lineLimit(1)
            }
            TableColumn("Time") { bookmark in
                Text(bookmark.time.clock)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 64, ideal: 80, max: 110)
        }
        .contextMenu(forSelectionType: MediaBookmark.ID.self) { ids in
            let items = store.bookmarks.filter { ids.contains($0.id) }
            if let first = items.first, items.count == 1 {
                Button { jump(to: first) } label: { Label("Jump to bookmark", systemImage: "play") }
                Button { editingBookmark = first } label: { Label("Rename…", systemImage: "pencil") }
            }
            if !items.isEmpty {
                Button { copy(items) } label: { Label("Copy", systemImage: "doc.on.doc") }
                Divider()
                Button(role: .destructive) {
                    store.remove(ids: ids)
                    selection.subtract(ids)
                } label: {
                    Label("Remove", systemImage: "trash")
                }
            }
        } primaryAction: { ids in
            if let first = store.bookmarks.first(where: { ids.contains($0.id) }) {
                jump(to: first)
            }
        }
    }

    private var compactList: some View {
        List {
            ForEach(store.bookmarks) { bookmark in
                Button {
                    jump(to: bookmark)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bookmark.name)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if !bookmark.notes.isEmpty {
                                Text(bookmark.notes)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(bookmark.time.clock)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: MacLCMetrics.hitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        store.remove(bookmark)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button {
                        editingBookmark = bookmark
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .tint(.blue)
                }
                .contextMenu {
                    Button { jump(to: bookmark) } label: { Label("Jump to bookmark", systemImage: "play") }
                    Button { editingBookmark = bookmark } label: { Label("Rename…", systemImage: "pencil") }
                    Button { copy([bookmark]) } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Divider()
                    Button(role: .destructive) { store.remove(bookmark) } label: { Label("Remove", systemImage: "trash") }
                }
            }
        }
    }

    private func addAtCurrentTime() {
        let count = store.bookmarks.count + 1
        store.add(at: player.time, name: "Bookmark \(count)", notes: "")
    }

    private func jump(to bookmark: MediaBookmark) {
        store.jump(to: bookmark)
        if player.length > .zero {
            player.seek(to: bookmark.time.seconds / player.length.seconds)
        }
    }

    private func copy(_ bookmarks: [MediaBookmark]) {
        guard !bookmarks.isEmpty else { return }
        let text = bookmarks.map { "\($0.name) - \($0.time.clock)" }.joined(separator: "\n")
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - Bookmark Editor Sheet

private struct BookmarkEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let original: MediaBookmark
    let onSave: (MediaBookmark) -> Void

    @State private var name: String
    @State private var notes: String
    @State private var hours: Int
    @State private var minutes: Int
    @State private var seconds: Int

    init(bookmark: MediaBookmark, onSave: @escaping (MediaBookmark) -> Void) {
        self.original = bookmark
        self.onSave = onSave
        _name = State(initialValue: bookmark.name)
        _notes = State(initialValue: bookmark.notes)
        let total = max(0, Int(bookmark.time.seconds))
        _hours = State(initialValue: total / 3600)
        _minutes = State(initialValue: (total / 60) % 60)
        _seconds = State(initialValue: total % 60)
    }

    private var editedTime: Duration {
        .seconds(hours * 3600 + minutes * 60 + seconds)
    }

    var body: some View {
        Form {
            Section("Bookmark") {
                TextField("Name", text: $name)
                TextField("Description", text: $notes, axis: .vertical)
                    .lineLimit(2...4)
            }
            Section("Time (\(editedTime.clock))") {
                Stepper("Hours: \(hours)", value: $hours, in: 0...99)
                Stepper("Minutes: \(minutes)", value: $minutes, in: 0...59)
                Stepper("Seconds: \(seconds)", value: $seconds, in: 0...59)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Edit bookmark")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var updated = original
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    updated.name = trimmed.isEmpty ? original.name : trimmed
                    updated.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    updated.time = editedTime
                    onSave(updated)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 400, minHeight: 280)
        #endif
    }
}

// MARK: - Demo Backend

private final class DemoBookmarksState {
    weak var store: BookmarksStore?
}

private enum DemoBookmarksRegistry {
    static let states = NSMapTable<MacLCDemoBackend, DemoBookmarksState>.weakToStrongObjects()

    static func state(for backend: MacLCDemoBackend) -> DemoBookmarksState {
        if let existing = states.object(forKey: backend) { return existing }
        let created = DemoBookmarksState()
        states.setObject(created, forKey: backend)
        return created
    }
}

extension MacLCDemoBackend: BookmarksBackend {
    public func attach(_ store: BookmarksStore) {
        let state = DemoBookmarksRegistry.state(for: self)
        state.store = store
        store.mediaTitle = "Sample Video 1"
        store.bookmarks = [
            MediaBookmark(id: "bm-1", name: "Opening scene", notes: "Wide aerial shot", time: .seconds(42)),
            MediaBookmark(id: "bm-2", name: "Main theme", notes: "Orchestral cue begins", time: .seconds(735)),
            MediaBookmark(id: "bm-3", name: "Key dialogue", notes: "Interview highlight", time: .seconds(2_048)),
            MediaBookmark(id: "bm-4", name: "End credits", notes: "Closing track", time: .seconds(5_310)),
        ]
    }

    public func addBookmark(at time: Duration, name: String, notes: String) {
        guard let store = DemoBookmarksRegistry.state(for: self).store else { return }
        store.bookmarks.append(MediaBookmark(name: name, notes: notes, time: time))
        store.bookmarks.sort { $0.time < $1.time }
    }

    public func updateBookmark(_ bookmark: MediaBookmark) {
        guard let store = DemoBookmarksRegistry.state(for: self).store,
              let index = store.bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        store.bookmarks[index] = bookmark
        store.bookmarks.sort { $0.time < $1.time }
    }

    public func removeBookmarks(ids: Set<MediaBookmark.ID>) {
        guard let store = DemoBookmarksRegistry.state(for: self).store else { return }
        store.bookmarks.removeAll { ids.contains($0.id) }
    }

    public func clearBookmarks() {
        DemoBookmarksRegistry.state(for: self).store?.bookmarks.removeAll()
    }

    public func jump(to bookmark: MediaBookmark) {
        guard let player, player.length > .zero else { return }
        seek(toPosition: min(max(bookmark.time.seconds / player.length.seconds, 0), 1))
    }
}

#Preview("Bookmarks") {
    let app = MacLCDemoBackend.makeApp()
    let bookmarks = BookmarksStore(backend: MacLCDemoBackend())
    NavigationStack {
        MacLCBookmarksView()
    }
    .maclcEnvironment(app)
    .environment(bookmarks)
}
