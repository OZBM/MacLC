/*****************************************************************************
 * MacLCPluginSettingsBackend.swift: the core options behind MacLCUI settings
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

/* SettingsBackend over the core configuration, through MacLCConfigSafe (wrappers
 * of the core's config getters and setters that skip options this build
 * lacks). The
 * shared screen has no Apply button, so every change is saved at once.
 * "<list>-<module>" ids (control-growl, audio-filter-normvol...) switch a
 * module inside a colon-separated list option, as the simple preferences do. */

import Foundation

final class MacLCPluginSettingsBackend: SettingsBackend {
    private let catalog: [SettingSection]
    private let kinds: [String: SettingDescriptor.Kind]

    init(sections: [SettingSection]) {
        catalog = sections
        kinds = Dictionary(sections.flatMap(\.groups).flatMap(\.settings).map { ($0.id, $0.kind) },
                           uniquingKeysWith: { first, _ in first })
    }

    func sections() -> [SettingSection] { catalog }

    func value(for id: String) -> SettingValue? {
        if id == "language" {
            guard let language = MacLCInterfaceLanguage(),
                  case .choice(let choices) = kinds[id],
                  choices.contains(where: { $0.value == language }) else { return .string("auto") }
            return .string(language)
        }
        guard let kind = kinds[id] else { return nil }
        if let (list, module) = Self.moduleSwitch(id) {
            return .bool(Self.modules(in: list).contains(module))
        }
        guard MacLCConfigExists(id) else { return nil }
        switch kind {
        case .toggle: return .bool(MacLCConfigGetInt(id, 0) != 0)
        case .integer:
            let core = Double(MacLCConfigGetInt(id, 0))
            return .int(Int((core / (MacLCSettingsCatalog.coreScale[id] ?? 1)).rounded()))
        case .decimal: return .double(Double(MacLCConfigGetFloat(id, 0)))
        case .text, .path: return .string(Self.string(id) ?? "")
        // Choices of integer options keep their value as text, like the catalog.
        case .choice, .hotkey: return .string(Self.string(id) ?? String(MacLCConfigGetInt(id, 0)))
        }
    }

    func setValue(_ value: SettingValue, for id: String) {
        if id == "language", case .string(let language) = value {
            setInterfaceLanguage(language)
            return
        }
        if let (list, module) = Self.moduleSwitch(id), case .bool(let on) = value {
            var modules = Self.modules(in: list).filter { $0 != module }
            if on { modules.append(module) }
            MacLCConfigPutPsz(list, modules.joined(separator: ":"))
        } else {
            // Each Put is a no-op for an option of another type, so trying the
            // matching ones is safe.
            switch value {
            case .bool(let on): MacLCConfigPutInt(id, on ? 1 : 0)
            case .int(let number):
                MacLCConfigPutInt(id, Int64((Double(number) * (MacLCSettingsCatalog.coreScale[id] ?? 1)).rounded()))
            case .double(let number): MacLCConfigPutFloat(id, Float(number))
            case .string(let text):
                MacLCConfigPutPsz(id, text)
                if let number = Int64(text) { MacLCConfigPutInt(id, number) }
            }
        }
        MacLCConfigSave()
    }

    func resetAll() {
        setInterfaceLanguage("auto")
        MacLCConfigResetAll()
    }

    private func setInterfaceLanguage(_ language: String) {
        let defaults = UserDefaults.standard
        if language == "auto" {
            defaults.removeObject(forKey: "language")
            defaults.removeObject(forKey: "AppleLanguages")
            return
        }

        let locale: String = switch language {
        case "zh_CN": "zh-Hans"
        case "zh_TW": "zh-Hant"
        default: language.replacingOccurrences(of: "_", with: "-")
        }
        defaults.set(language, forKey: "language")
        defaults.set([locale], forKey: "AppleLanguages")
    }

    private static let moduleLists = ["audio-filter", "video-filter", "sub-source", "control", "extraintf"]

    private static func moduleSwitch(_ id: String) -> (list: String, module: String)? {
        guard !MacLCConfigExists(id), let list = moduleLists.first(where: { id.hasPrefix($0 + "-") }) else { return nil }
        return (list, String(id.dropFirst(list.count + 1)))
    }

    private static func modules(in list: String) -> [String] {
        (string(list) ?? "").split(separator: ":").map(String.init).filter { !$0.isEmpty }
    }

    private static func string(_ id: String) -> String? {
        guard let value = MacLCConfigGetPsz(id) else { return nil }
        defer { free(value) }
        return String(cString: value)
    }
}
