/*****************************************************************************
 * MacLCPluginAddonsBackend.swift: the Mac add-ons store for MacLCUI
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

/* AddonsBackend over the plugin's Objective-C MacLCAddonStore. Both share the
 * same UserDefaults list and change notification, so edits from either the
 * AppKit add-ons screen or the SwiftUI shell stay in sync. */

import Foundation

final class MacLCPluginAddonsBackend: AddonsBackend {
    private let addonStore: MacLCAddonStore
    private weak var store: AddonsStore?
    private nonisolated(unsafe) var observer: (any NSObjectProtocol)?

    init(addonStore: MacLCAddonStore = .shared) {
        self.addonStore = addonStore
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func sync() {
        guard let store else { return }
        let installed = addonStore.installedAddons.map(Self.info)
        if store.installed != installed {
            store.installed = installed
        }
    }

    // MARK: AddonsBackend

    func attach(_ store: AddonsStore) {
        self.store = store
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .MacLCAddonsDidChange,
            object: addonStore,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sync()
            }
        }
        sync()
    }

    func fetchAddon(at address: String) async throws -> AddonInfo {
        guard let transportURL = MacLCAddonStore.transportURL(forAddress: address) else {
            throw AddonError(
                title: String(localized: "That address doesn't look right"),
                detail: String(localized: "Paste the add-on's install link: it usually ends in manifest.json or starts with stremio://.")
            )
        }
        let pending = PendingRequest<AddonInfo>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.start(continuation) {
                    addonStore.fetchAddon(fromAddress: transportURL) { addon, error in
                        MainActor.assumeIsolated {
                            if let addon {
                                pending.finish(.success(Self.info(addon)))
                            } else {
                                pending.finish(.failure(Self.addonError(for: error)))
                            }
                        }
                    }
                }
            }
        } onCancel: {
            pending.cancel()
        }
    }

    func install(_ addon: AddonInfo) {
        guard let native = try? MacLCAddon(transportURL: addon.transportURL, manifestData: addon.manifest) else { return }
        addonStore.installAddon(native)
    }

    func remove(_ addon: AddonInfo) {
        guard let native = addonStore.installedAddons.first(where: { $0.identifier == addon.id }) else { return }
        addonStore.remove(native)
    }

    func discover() async throws -> [AddonCatalogSection] {
        let catalogs = addonStore.addonCatalogs.filter { $0.type == "all" }
        var sections: [AddonCatalogSection] = []
        sections.reserveCapacity(catalogs.count)
        for catalog in catalogs {
            // fetchAddonCatalog:completion: already runs +communityAddons:forType:
            // for Cinemeta's community catalog; do not apply it a second time.
            let addons = try await fetchCatalog(catalog)
            sections.append(AddonCatalogSection(id: catalog.identifier, name: catalog.name, addons: addons))
        }
        return sections
    }

    private func fetchCatalog(_ catalog: MacLCAddonCatalog) async throws -> [AddonInfo] {
        let pending = PendingRequest<[AddonInfo]>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.start(continuation) {
                    addonStore.fetchAddonCatalog(catalog) { addons, error in
                        MainActor.assumeIsolated {
                            if let addons {
                                pending.finish(.success(addons.map(Self.info)))
                            } else {
                                pending.finish(.failure(Self.addonError(for: error)))
                            }
                        }
                    }
                }
            }
        } onCancel: {
            pending.cancel()
        }
    }

    // MARK: Mapping

    private static func info(_ addon: MacLCAddon) -> AddonInfo {
        var backgroundURL: URL?
        var requiresConfiguration = false
        if let json = try? JSONSerialization.jsonObject(with: addon.manifestData) as? [String: Any] {
            if let raw = json["background"] as? String, !raw.isEmpty {
                let url = URL(string: raw)
                    ?? (raw.contains("|") ? URL(string: raw.replacingOccurrences(of: "|", with: "%7C")) : nil)
                if let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                    backgroundURL = url
                }
            }
            if let hints = json["behaviorHints"] as? [String: Any],
               let required = hints["configurationRequired"] as? Bool {
                requiresConfiguration = required
            }
        }
        return AddonInfo(
            id: addon.identifier,
            name: addon.name,
            version: addon.version,
            summary: addon.addonDescription,
            logoURL: addon.logoURL,
            backgroundURL: backgroundURL,
            transportURL: addon.transportURL,
            types: addon.types,
            resources: addon.resourceNames,
            configureURL: addon.configureURL,
            requiresConfiguration: requiresConfiguration,
            isRemovable: addon.isRemovable,
            manifest: addon.manifestData
        )
    }

    private static func addonError(for error: (any Error)?) -> AddonError {
        if let nsError = error as NSError? {
            if let host = MacLCAddonsUnresolvedHost(nsError) {
                return AddonError(
                    title: String(localized: "Couldn't reach \(host)"),
                    detail: String(localized: "Check the address and your internet connection, then try again.")
                )
            }
            if nsError.domain == MacLCAddonsErrorDomain {
                switch nsError.code {
                case MacLCAddonsError.badAddress.rawValue:
                    return AddonError(
                        title: String(localized: "That address doesn't look right"),
                        detail: String(localized: "Paste the add-on's install link: it usually ends in manifest.json or starts with stremio://.")
                    )
                case MacLCAddonsError.httpStatus.rawValue:
                    let status = (nsError.userInfo["status"] as? NSNumber)?.intValue ?? 0
                    return AddonError(
                        title: status > 0 ? "The server answered with error \(status)" : "The server isn't responding",
                        detail: String(localized: "Check the address or try again in a moment.")
                    )
                case MacLCAddonsError.notAnAddon.rawValue, MacLCAddonsError.badResponse.rawValue:
                    return AddonError(
                        title: String(localized: "Not a MacLC add-on"),
                        detail: String(localized: "This address didn't return a valid add-on manifest.")
                    )
                default:
                    break
                }
            }
            if nsError.domain == NSURLErrorDomain {
                if nsError.code == NSURLErrorTimedOut {
                    return AddonError(
                        title: String(localized: "The server took too long to respond"),
                        detail: String(localized: "Check your internet connection and try again.")
                    )
                }
                return AddonError(
                    title: String(localized: "Couldn't reach the add-on"),
                    detail: String(localized: "Check your internet connection and try again.")
                )
            }
        }
        return AddonError(
            title: String(localized: "Couldn't read this add-on"),
            detail: error?.localizedDescription ?? "This address didn't return a valid add-on manifest."
        )
    }
}

/// Bridges a cancellable MacLCAddonRequest to CheckedContinuation, guaranteeing
/// the continuation is resumed exactly once even when cancellation races with completion.
private nonisolated final class PendingRequest<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, any Error>?
    private var request: MacLCAddonRequest?
    private var cancelled = false

    init() {}

    func start(_ continuation: CheckedContinuation<Value, any Error>,
               makeRequest: () -> MacLCAddonRequest) {
        let alreadyCancelled: Bool = lock.withLock {
            if cancelled { return true }
            self.continuation = continuation
            return false
        }
        if alreadyCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        let req = makeRequest()
        let cancelNow: Bool = lock.withLock {
            if cancelled { return true }
            if self.continuation != nil { self.request = req }
            return false
        }
        if cancelNow {
            req.cancel()
        }
    }

    func finish(_ result: Result<Value, any Error>) {
        let cont: CheckedContinuation<Value, any Error>? = lock.withLock {
            let c = continuation
            continuation = nil
            request = nil
            return c
        }
        cont?.resume(with: result)
    }

    func cancel() {
        let (cont, req): (CheckedContinuation<Value, any Error>?, MacLCAddonRequest?) = lock.withLock {
            cancelled = true
            let c = continuation
            let r = request
            continuation = nil
            request = nil
            return (c, r)
        }
        req?.cancel()
        cont?.resume(throwing: CancellationError())
    }
}
