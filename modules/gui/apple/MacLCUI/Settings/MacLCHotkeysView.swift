/*****************************************************************************
 * MacLCHotkeysView.swift: keyboard shortcuts viewer and recorder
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

/* Replaces MacLCShortcutsSettingsViewController, its modal key-capture sheet,
 * VLCHotkeyChangeWindow, and the Hotkeys tab of VLCSimplePrefsController
 * (UI/SimplePreferences.xib). Reads and writes core "key-*" options through
 * SettingsStore. On macOS, captures key combinations with SwiftUI .onKeyPress;
 * on iOS and visionOS, displays each shortcut and lets the user clear or reset it. */

import Foundation
import SwiftUI

/// Formats core shortcut strings (e.g. "Command+Shift+Left") into readable symbols
/// and encodes macOS SwiftUI KeyPress values back to core option strings.
public enum MacLCShortcutFormatter {

    /// Core shortcuts reserved by macOS standard menus (mirrors VLCSimplePrefsController).
    public static let reservedSystemShortcuts: Set<String> = [
        "command+c", "command+x", "command+v", "command+a", "command+,",
        "command+h", "command+alt+h", "command+m", "command+w",
    ]

    /// Converts a core shortcut string (supporting both "+" and "-" delimiters)
    /// into a compact display string such as "⌘⇧←" or "Space".
    public static func displayString(for raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "—" }

        // Multiple bindings can be tab-separated in libvlc; display the primary one.
        let primary = trimmed.split(separator: "\t", maxSplits: 1).first.map(String.init) ?? trimmed
        let (modifiers, keyToken) = parse(primary)

        var symbols = ""
        if modifiers.contains(.control) { symbols += "⌃" }
        if modifiers.contains(.option) { symbols += "⌥" }
        if modifiers.contains(.shift) { symbols += "⇧" }
        if modifiers.contains(.command) { symbols += "⌘" }

        let keyLabel = displayKeyToken(keyToken)
        if symbols.isEmpty { return keyLabel }
        return keyLabel.count > 1 ? "\(symbols) \(keyLabel)" : "\(symbols)\(keyLabel)"
    }

    /// Normalizes a raw shortcut string for conflict comparison.
    public static func normalized(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let primary = trimmed.split(separator: "\t", maxSplits: 1).first.map(String.init) ?? trimmed
        let (modifiers, keyToken) = parse(primary)
        var parts: [String] = []
        if modifiers.contains(.command) { parts.append("command") }
        if modifiers.contains(.control) { parts.append("ctrl") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.option) { parts.append("alt") }
        parts.append(keyToken.lowercased())
        return parts.joined(separator: "+")
    }

    private struct Modifiers: OptionSet {
        let rawValue: Int
        static let command = Modifiers(rawValue: 1 << 0)
        static let control = Modifiers(rawValue: 1 << 1)
        static let shift = Modifiers(rawValue: 1 << 2)
        static let option = Modifiers(rawValue: 1 << 3)
    }

    private static func parse(_ raw: String) -> (Modifiers, String) {
        var remaining = raw
        var modifiers: Modifiers = []

        let prefixMap: [(String, Modifiers)] = [
            ("command+", .command), ("command-", .command), ("meta+", .command), ("meta-", .command),
            ("ctrl+", .control), ("ctrl-", .control), ("control+", .control), ("control-", .control),
            ("shift+", .shift), ("shift-", .shift),
            ("alt+", .option), ("alt-", .option), ("option+", .option), ("option-", .option),
        ]

        var matched = true
        while matched {
            matched = false
            let lower = remaining.lowercased()
            for (prefix, flag) in prefixMap where lower.hasPrefix(prefix) {
                modifiers.insert(flag)
                remaining.removeFirst(prefix.count)
                matched = true
                break
            }
        }
        return (modifiers, remaining)
    }

    private static func displayKeyToken(_ token: String) -> String {
        switch token.lowercased() {
        case "up": "↑"
        case "down": "↓"
        case "left": "←"
        case "right": "→"
        case "space": "Space"
        case "esc", "escape": "⎋"
        case "enter", "return": "↩"
        case "tab": "⇥"
        case "backspace": "⌫"
        case "delete": "⌦"
        case "page up": "⇞"
        case "page down": "⇟"
        case "home": "↖"
        case "end": "↘"
        default:
            token.count == 1 ? token.uppercased() : token
        }
    }

    #if os(macOS)
    /// Encodes a macOS SwiftUI KeyPress into the core shortcut format (e.g. "Command+Shift+Left").
    /// Returns nil when Escape is pressed without modifiers so Esc dismisses the sheet.
    public static func encode(press: KeyPress) -> String? {
        let mods = press.modifiers
        if press.key == .escape, mods.isEmpty {
            return nil
        }

        var parts: [String] = []
        if mods.contains(.command) { parts.append("Command") }
        if mods.contains(.control) { parts.append("Ctrl") }
        if mods.contains(.shift) { parts.append("Shift") }
        if mods.contains(.option) { parts.append("Alt") }

        guard let keyName = keyName(for: press) else { return nil }
        parts.append(keyName)
        return parts.joined(separator: "+")
    }

    private static func keyName(for press: KeyPress) -> String? {
        let key = press.key
        if key == .upArrow { return "Up" }
        if key == .downArrow { return "Down" }
        if key == .leftArrow { return "Left" }
        if key == .rightArrow { return "Right" }
        if key == .space { return "Space" }
        if key == .tab { return "Tab" }
        if key == .return { return "Enter" }
        if key == .delete { return "Backspace" }
        if key == .deleteForward { return "Delete" }
        if key == .escape { return "Esc" }
        if key == .home { return "Home" }
        if key == .end { return "End" }
        if key == .pageUp { return "Page Up" }
        if key == .pageDown { return "Page Down" }

        // Function keys F1...F12 arrive in the AppKit Private Use Area (0xF704...0xF70F).
        if let scalar = press.characters.unicodeScalars.first,
           scalar.value >= 0xF704, scalar.value <= 0xF70F {
            return "F\(scalar.value - 0xF704 + 1)"
        }

        let ch = String(key.character).lowercased()
        guard !ch.isEmpty, ch.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            return nil
        }
        return ch
    }
    #endif
}

/// Lists keyboard shortcut actions with their assigned shortcuts and opens a sheet
/// to record, clear, or reset a binding.
public struct MacLCHotkeysView: View {
    @Environment(SettingsStore.self) private var settings

    private let groups: [SettingSection.Group]
    private let title: String
    private let embedded: Bool

    @State private var filterText = ""
    @State private var editingDescriptor: SettingDescriptor?
    @State private var showResetConfirmation = false

    public init(descriptors: [SettingDescriptor] = MacLCSettingsCatalog.allHotkeys,
                title: String = "Shortcuts") {
        self.groups = [.init(title: nil, settings: descriptors)]
        self.title = title
        self.embedded = false
    }

    public init(groups: [SettingSection.Group],
                title: String = "Shortcuts") {
        self.groups = groups
        self.title = title
        self.embedded = false
    }

    /// Embedded initializer used inside MacLCSettingsView so search and toolbar
    /// stay owned by the parent settings container.
    init(groups: [SettingSection.Group], title: String, embedded: Bool) {
        self.groups = groups
        self.title = title
        self.embedded = embedded
    }

    private var allDescriptors: [SettingDescriptor] {
        groups.flatMap(\.settings).filter { $0.kind == .hotkey }
    }

    /// Combines visible hotkey descriptors with any other hotkey descriptors in
    /// SettingsStore so conflict detection catches collisions across all panes.
    private var conflictScopeDescriptors: [SettingDescriptor] {
        var seen: Set<String> = []
        var result: [SettingDescriptor] = []
        let storeHotkeys = settings.sections
            .flatMap(\.groups)
            .flatMap(\.settings)
            .filter { $0.kind == .hotkey }
        for descriptor in allDescriptors + storeHotkeys {
            if seen.insert(descriptor.id).inserted {
                result.append(descriptor)
            }
        }
        return result
    }

    private var filteredGroups: [SettingSection.Group] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            return groups.compactMap { group in
                let hotkeys = group.settings.filter { $0.kind == .hotkey }
                return hotkeys.isEmpty ? nil : SettingSection.Group(title: group.title, settings: hotkeys)
            }
        }
        return groups.compactMap { group in
            let matches = group.settings.filter { descriptor in
                guard descriptor.kind == .hotkey else { return false }
                let raw = rawShortcut(for: descriptor)
                let formatted = MacLCShortcutFormatter.displayString(for: raw)
                return descriptor.title.localizedCaseInsensitiveContains(query)
                    || (descriptor.help?.localizedCaseInsensitiveContains(query) ?? false)
                    || descriptor.id.localizedCaseInsensitiveContains(query)
                    || raw.localizedCaseInsensitiveContains(query)
                    || formatted.localizedCaseInsensitiveContains(query)
            }
            return matches.isEmpty ? nil : SettingSection.Group(title: group.title, settings: matches)
        }
    }

    public var body: some View {
        Group {
            if embedded {
                contentList
            } else {
                contentList
                    .navigationTitle(title)
                    .searchable(text: $filterText, prompt: "Filter shortcuts")
                    .toolbar {
                        ToolbarItem(placement: .automatic) {
                            Button("Reset Shortcuts", role: .destructive) {
                                showResetConfirmation = true
                            }
                        }
                    }
            }
        }
        .sheet(item: $editingDescriptor) { descriptor in
            MacLCHotkeyRecorderSheet(
                descriptor: descriptor,
                currentRaw: rawShortcut(for: descriptor),
                allHotkeys: conflictScopeDescriptors,
                currentShortcutLookup: rawShortcut(for:),
                onSave: { newRaw, conflictingIDs in
                    for conflictID in conflictingIDs {
                        settings.setValue(.string(""), for: conflictID)
                    }
                    settings.setValue(.string(newRaw), for: descriptor.id)
                },
                onClear: {
                    settings.setValue(.string(""), for: descriptor.id)
                },
                onResetDefault: {
                    resetSingle(descriptor)
                }
            )
        }
        .confirmationDialog("Reset all shortcuts to defaults?",
                            isPresented: $showResetConfirmation,
                            titleVisibility: .visible) {
            Button("Reset Shortcuts", role: .destructive) {
                resetAllDisplayed()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Custom keyboard shortcuts will be restored to their default assignments.")
        }
    }

    @ViewBuilder
    private var contentList: some View {
        if filteredGroups.isEmpty {
            if !filterText.isEmpty {
                ContentUnavailableView.search(text: filterText)
            } else {
                ContentUnavailableView("No shortcuts", systemImage: "command",
                                       description: Text("No keyboard shortcuts are available."))
            }
        } else {
            Form {
                ForEach(Array(filteredGroups.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group.settings) { descriptor in
                            shortcutRow(for: descriptor)
                        }
                    } header: {
                        if let header = group.title {
                            Text(header)
                        }
                    }
                }
                if embedded {
                    Section {
                        Button("Reset All Shortcuts…", role: .destructive) {
                            showResetConfirmation = true
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func shortcutRow(for descriptor: SettingDescriptor) -> some View {
        let raw = rawShortcut(for: descriptor)
        let display = MacLCShortcutFormatter.displayString(for: raw)

        return Button {
            editingDescriptor = descriptor
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(descriptor.title)
                        .foregroundStyle(.primary)
                    if let help = descriptor.help {
                        Text(help)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
                Text(display)
                    .font(.callout.monospaced())
                    .foregroundStyle(raw.isEmpty ? .tertiary : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .frame(minHeight: MacLCMetrics.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(descriptor.title)
        .accessibilityValue(raw.isEmpty ? "Not set" : display)
        .accessibilityHint("Opens shortcut editor")
        .swipeActions(edge: .trailing) {
            if !raw.isEmpty {
                Button("Clear", role: .destructive) {
                    settings.setValue(.string(""), for: descriptor.id)
                }
            }
        }
        .contextMenu {
            Button {
                editingDescriptor = descriptor
            } label: {
                #if os(macOS)
                Label("Change Shortcut…", systemImage: "keyboard")
                #else
                Label("View Shortcut…", systemImage: "keyboard")
                #endif
            }
            if !raw.isEmpty {
                Button(role: .destructive) {
                    settings.setValue(.string(""), for: descriptor.id)
                } label: {
                    Label("Clear Shortcut", systemImage: "xmark.circle")
                }
            }
            Button {
                resetSingle(descriptor)
            } label: {
                Label("Reset to Default", systemImage: "arrow.counterclockwise")
            }
        }
    }

    private func rawShortcut(for descriptor: SettingDescriptor) -> String {
        if let stored = settings.value(for: descriptor.id) {
            if case .string(let s) = stored { return s }
        }
        if case .string(let fallback) = MacLCSettingsCatalog.defaultValues[descriptor.id] {
            return fallback
        }
        return ""
    }

    private func resetSingle(_ descriptor: SettingDescriptor) {
        if case .string(let fallback) = MacLCSettingsCatalog.defaultValues[descriptor.id] {
            settings.setValue(.string(fallback), for: descriptor.id)
        } else {
            settings.setValue(.string(""), for: descriptor.id)
        }
    }

    private func resetAllDisplayed() {
        for descriptor in allDescriptors {
            resetSingle(descriptor)
        }
    }
}

/// Modal sheet for recording a new shortcut on macOS or inspecting/clearing on iOS and visionOS.
private struct MacLCHotkeyRecorderSheet: View {
    @Environment(\.dismiss) private var dismiss

    let descriptor: SettingDescriptor
    let currentRaw: String
    let allHotkeys: [SettingDescriptor]
    let currentShortcutLookup: (SettingDescriptor) -> String
    let onSave: (String, [String]) -> Void
    let onClear: () -> Void
    let onResetDefault: () -> Void

    @State private var capturedRaw: String?
    @State private var reservedWarning = false
    @FocusState private var isCapturing: Bool

    private var activeRaw: String {
        capturedRaw ?? currentRaw
    }

    private var conflictingDescriptors: [SettingDescriptor] {
        guard let candidate = capturedRaw, !candidate.isEmpty else { return [] }
        let target = MacLCShortcutFormatter.normalized(candidate)
        return allHotkeys.filter { other in
            other.id != descriptor.id
                && MacLCShortcutFormatter.normalized(currentShortcutLookup(other)) == target
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text(descriptor.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                #if os(macOS)
                Text("Press a new key combination, or press Escape to cancel.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                #else
                Text("Shortcuts can be recorded on Mac. You can clear or restore this shortcut here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                #endif
            }

            shortcutReadout
                #if os(macOS)
                .focusable()
                .focused($isCapturing)
                .onKeyPress(phases: .down) { press in
                    handleKeyPress(press)
                }
                .onAppear { isCapturing = true }
                #endif

            if reservedWarning {
                Label("That shortcut is reserved by the system.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            } else if let conflict = conflictingDescriptors.first {
                Label("Will replace shortcut for \"\(conflict.title)\".", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            actionButtons
        }
        .padding(24)
        #if os(macOS)
        .frame(minWidth: 380, idealWidth: 420)
        #else
        .presentationDetents([.medium])
        #endif
    }

    private var shortcutReadout: some View {
        let display = activeRaw.isEmpty
            ? "No shortcut"
            : MacLCShortcutFormatter.displayString(for: activeRaw)
        return Text(display)
            .font(.title2.monospaced().weight(.semibold))
            .foregroundStyle(capturedRaw != nil ? .primary : .secondary)
            .frame(minWidth: 200, minHeight: 52)
            .padding(.horizontal, 20)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel("Shortcut")
            .accessibilityValue(display)
    }

    private var actionButtons: some View {
        MacLCGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                Button("Cancel") { dismiss() }
                    .maclcGlassButton()
                    .keyboardShortcut(.cancelAction)

                Button("Clear", role: .destructive) {
                    onClear()
                    dismiss()
                }
                .maclcGlassButton()
                .disabled(currentRaw.isEmpty && capturedRaw == nil)

                Button("Default") {
                    onResetDefault()
                    dismiss()
                }
                .maclcGlassButton()

                #if os(macOS)
                Button("Save") {
                    if let capturedRaw {
                        onSave(capturedRaw, conflictingDescriptors.map(\.id))
                    }
                    dismiss()
                }
                .maclcGlassButton(prominent: true)
                .disabled(capturedRaw == nil || reservedWarning)
                .keyboardShortcut(.defaultAction)
                #else
                Button("Done") { dismiss() }
                    .maclcGlassButton(prominent: true)
                #endif
            }
        }
    }

    #if os(macOS)
    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        guard let encoded = MacLCShortcutFormatter.encode(press: press) else {
            // Let bare Escape fall through to the Cancel button.
            return .ignored
        }
        let normalized = MacLCShortcutFormatter.normalized(encoded)
        if MacLCShortcutFormatter.reservedSystemShortcuts.contains(normalized) {
            reservedWarning = true
            capturedRaw = nil
            return .handled
        }
        reservedWarning = false
        capturedRaw = encoded
        return .handled
    }
    #endif
}

#Preview("Shortcuts") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCHotkeysView(groups: MacLCSettingsCatalog.shortcutsSection.groups)
    }
    .maclcEnvironment(app)
}
