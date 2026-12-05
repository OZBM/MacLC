/*****************************************************************************
 * MacLCPluginExtrasTools.swift: the plugin's secondary-screen backends, tools half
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

/* Open options, effects, messages, convert, errors and HDR telemetry of
 * MacLCPluginExtrasBackend (see MacLCPluginExtrasLibrary.swift). The
 * protocol methods forward to MacLCPluginExtrasTools, which holds the state. */

import Foundation

final class MacLCPluginExtrasTools {
    var options: [String: SettingValue] = [:]
}

extension MacLCPluginExtrasBackend {
    func attach(_ store: OpenMediaStore) {}
    func refreshDevices() {}
    func prepareOptions(_ options: OpenMediaOptions, for items: [MediaItem]) {}

    func attach(_ store: EffectsStore) {}
    func option(_ name: String) -> SettingValue? { tools.options[name] }
    func setOption(_ value: SettingValue, for name: String) { tools.options[name] = value }

    func attach(_ store: MessagesStore) {}
    func startLogging() {}
    func stopLogging() {}
    func refreshMessages() {}
    func clearMessages() {}

    func attach(_ store: ConvertStore) {}
    func startConversion(source: URL, profile: ConvertProfile, destination: ConvertDestination) {}
    func cancelConversion() {}
    func saveCustomProfile(_ profile: ConvertProfile) {}
    func deleteProfile(id: ConvertProfile.ID) {}

    func attach(_ store: ErrorsStore) {}
    func clearErrors() {}
    func dismissError(id: ErrorEntry.ID) {}

    func attach(_ store: HDRTelemetryStore) {}
    func refreshTelemetry() {}
}
