/*****************************************************************************
 * MacLCYouTubeSignIn.swift: Google sign-in sheet and Keychain cookie store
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

import Foundation
import Observation
import Security
import SwiftUI
import WebKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Cookie model and Keychain storage

public struct MacLCYouTubeCookie: Codable, Hashable, Sendable {
    public var name: String
    public var value: String
    public var domain: String
    public var path: String
    public var expires: TimeInterval?

    public init(name: String, value: String, domain: String, path: String = "/", expires: TimeInterval? = nil) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.expires = expires
    }

    func isExpired(at now: Date = Date()) -> Bool {
        guard let expires else { return false }
        return expires <= now.timeIntervalSince1970
    }
}

public enum MacLCYouTubeCookieStore {
    public static let service = "org.maclc.youtube"
    public static let account = "cookies"

    public static func load() -> [MacLCYouTubeCookie] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let cookies = try? JSONDecoder().decode([MacLCYouTubeCookie].self, from: data) else {
            return []
        }
        return cookies
    }

    @discardableResult
    public static func save(_ cookies: [MacLCYouTubeCookie]) -> Bool {
        guard let data = try? JSONEncoder().encode(cookies) else { return false }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    public static func deleteAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func isYouTubeOrGoogleDomain(_ domain: String) -> Bool {
        let normalized = normalizedDomain(domain)
        return hostMatches(normalized, bases: ["youtube.com", "google.com"])
    }

    public static func isYouTubeDomain(_ domain: String) -> Bool {
        let normalized = normalizedDomain(domain)
        return hostMatches(normalized, bases: ["youtube.com"])
    }

    public static func hasSignedInSession(_ cookies: [MacLCYouTubeCookie], now: Date = Date()) -> Bool {
        var hasSAPISID = false
        var hasSID = false
        for cookie in cookies where !cookie.isExpired(at: now) && isYouTubeDomain(cookie.domain) {
            if cookie.name == "SAPISID" || cookie.name == "__Secure-3PAPISID" {
                hasSAPISID = !cookie.value.isEmpty
            } else if cookie.name == "SID" {
                hasSID = !cookie.value.isEmpty
            }
        }
        return hasSAPISID && hasSID
    }

    public static func sapisid(from cookies: [MacLCYouTubeCookie], now: Date = Date()) -> String? {
        let active = cookies.filter { !$0.isExpired(at: now) && isYouTubeDomain($0.domain) && !$0.value.isEmpty }
        if let primary = active.first(where: { $0.name == "SAPISID" }) {
            return primary.value
        }
        return active.first(where: { $0.name == "__Secure-3PAPISID" })?.value
    }

    public static func cookieHeader(for cookies: [MacLCYouTubeCookie], now: Date = Date()) -> String? {
        let pairs = cookies
            .filter { !$0.isExpired(at: now) && isYouTubeDomain($0.domain) && !$0.name.isEmpty }
            .map { "\($0.name)=\($0.value)" }
        return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
    }

    static func keptCookies(from httpCookies: [HTTPCookie]) -> [MacLCYouTubeCookie] {
        httpCookies.compactMap { cookie in
            guard isYouTubeOrGoogleDomain(cookie.domain), !cookie.name.isEmpty else { return nil }
            let expires: TimeInterval? = if let date = cookie.expiresDate, !cookie.isSessionOnly {
                date.timeIntervalSince1970
            } else {
                nil
            }
            return MacLCYouTubeCookie(
                name: cookie.name,
                value: cookie.value,
                domain: cookie.domain,
                path: cookie.path.isEmpty ? "/" : cookie.path,
                expires: expires
            )
        }
    }

    private static func normalizedDomain(_ domain: String) -> String {
        let lower = domain.lowercased()
        return lower.hasPrefix(".") ? String(lower.dropFirst()) : lower
    }

    fileprivate static func hostMatches(_ host: String, bases: [String]) -> Bool {
        let lower = host.lowercased()
        return bases.contains { base in
            lower == base || lower.hasSuffix("." + base)
        }
    }
}

// MARK: - Sign-in presentation controller

/// Observable sign-in state shared between MacLCPortableYouTubeBackend and
/// the YouTube screens.
///
/// `MacLCYouTubeView` must attach:
/// ```swift
/// .sheet(isPresented: Bindable(MacLCYouTubeSignInController.shared).isPresented) {
///     MacLCYouTubeSignInSheet()
/// }
/// ```
@Observable
public final class MacLCYouTubeSignInController {
    public static let shared = MacLCYouTubeSignInController()
    public static let accountDidChangeNotification = Notification.Name("MacLCYouTubePortableAccountDidChange")

    public var isPresented = false

    private var continuations: [UUID: AsyncStream<Void>.Continuation] = [:]

    private init() {}

    public func present() {
        isPresented = true
    }

    public func accountChanges() -> AsyncStream<Void> {
        let id = UUID()
        return AsyncStream { continuation in
            continuations[id] = continuation
            continuation.onTermination = { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.continuations.removeValue(forKey: id)
                }
            }
        }
    }

    private func notifyAccountChange() {
        for continuation in continuations.values {
            continuation.yield(())
        }
        NotificationCenter.default.post(name: Self.accountDidChangeNotification, object: self)
    }

    @discardableResult
    public func completeSignIn(with cookies: [MacLCYouTubeCookie]) -> Bool {
        guard !cookies.isEmpty, MacLCYouTubeCookieStore.save(cookies) else { return false }
        isPresented = false
        notifyAccountChange()
        return true
    }

    public func signOut() {
        MacLCYouTubeCookieStore.deleteAll()
        notifyAccountChange()
    }
}

// MARK: - Sign-in sheet

/// Google sign-in sheet using a non-persistent WKWebView.
///
/// `MacLCYouTubeView` must add `.sheet(isPresented: Bindable(MacLCYouTubeSignInController.shared).isPresented) { MacLCYouTubeSignInSheet() }`.
public struct MacLCYouTubeSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var model = SignInModel()

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                Divider()
                ZStack {
                    SignInWebView(model: model) { url in
                        openURL(url)
                    }
                    if let error = model.error {
                        ContentUnavailableView {
                            Label(error.title, systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(error.detail)
                        } actions: {
                            Button("Try Again") {
                                model.retry()
                            }
                            .maclcGlassButton(prominent: true)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                    }
                }
                Divider()
                statusBar
            }
            .navigationTitle("Sign In to YouTube")
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        MacLCYouTubeSignInController.shared.isPresented = false
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 600, idealHeight: 640)
        #endif
        .presentationDetents([.large])
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Sign in with your Google account to see your own YouTube in MacLC.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if model.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading")
            }
            if model.isSecure {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Secure connection")
            }
            Text(model.statusText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - WebView model & coordinator

private struct SignInFailure: Equatable {
    var title: String
    var detail: String
    var failingURL: URL?
}

@Observable
private final class SignInModel {
    static let signInURL = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https://www.youtube.com/")!

    var isLoading = true
    var isSecure = false
    var statusText = "accounts.google.com"
    var error: SignInFailure?
    var retryToken = 0

    func retry() {
        error = nil
        retryToken += 1
    }
}

private final class SignInWebCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
    let model: SignInModel
    let openExternalURL: (URL) -> Void
    weak var webView: WKWebView?
    weak var cookieStore: WKHTTPCookieStore?
    private var youtubeLoaded = false
    private var finalizing = false
    private var lastRetryToken = 0

    init(model: SignInModel, openExternalURL: @escaping (URL) -> Void) {
        self.model = model
        self.openExternalURL = openExternalURL
    }

    func attach(webView: WKWebView) {
        self.webView = webView
        let store = webView.configuration.websiteDataStore.httpCookieStore
        cookieStore = store
        store.add(self)
        load(SignInModel.signInURL)
    }

    func handleRetryIfNeeded() {
        guard model.retryToken != lastRetryToken else { return }
        lastRetryToken = model.retryToken
        let target = model.error?.failingURL
        let url: URL = if let target, Self.isWebURL(target), Self.isAllowedHost(target.host ?? "") {
            target
        } else {
            SignInModel.signInURL
        }
        finalizing = false
        youtubeLoaded = false
        load(url)
    }

    func tearDown() {
        cookieStore?.remove(self)
        cookieStore = nil
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.stopLoading()
    }

    private func load(_ url: URL) {
        model.error = nil
        model.isLoading = true
        webView?.load(URLRequest(url: url))
    }

    // MARK: Cookie detection

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        checkSession()
    }

    private func checkSession() {
        guard !finalizing, youtubeLoaded, let cookieStore else { return }
        cookieStore.getAllCookies { [weak self] httpCookies in
            Task { @MainActor [weak self] in
                guard let self, !self.finalizing else { return }
                let mapped = MacLCYouTubeCookieStore.keptCookies(from: httpCookies)
                guard MacLCYouTubeCookieStore.hasSignedInSession(mapped) else { return }
                self.finalizing = true
                self.model.isLoading = true
                self.model.isSecure = false
                self.model.statusText = "Finishing sign-in…"
                if MacLCYouTubeSignInController.shared.completeSignIn(with: mapped) {
                    self.tearDown()
                } else {
                    self.finalizing = false
                    self.model.isLoading = false
                    self.model.error = SignInFailure(
                        title: "Couldn't save your sign-in",
                        detail: "MacLC couldn't store your session in the Keychain. Try again.",
                        failingURL: nil
                    )
                }
            }
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else {
            return .cancel
        }
        if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
            return .allow
        }
        if url.scheme?.lowercased() == "about" {
            return .allow
        }
        if Self.isWebURL(url), Self.isAllowedHost(url.host ?? "") {
            return .allow
        }
        if Self.isWebURL(url) {
            openExternalURL(url)
            if navigationAction.targetFrame?.isMainFrame == true, !finalizing {
                model.isLoading = false
                model.error = SignInFailure(
                    title: "Sign-in opened in your browser",
                    detail: "Sign-in moved to \(url.host ?? "another page"). Return here and try again.",
                    failingURL: nil
                )
            }
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        youtubeLoaded = false
        model.error = nil
        model.isLoading = true
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard !finalizing else { return }
        let url = webView.url
        model.statusText = url?.host ?? ""
        model.isSecure = url?.scheme?.lowercased() == "https"
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        model.isLoading = false
        let host = webView.url?.host ?? ""
        youtubeLoaded = MacLCYouTubeCookieStore.hostMatches(host, bases: ["youtube.com"])
        checkSession()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleFailure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        model.isLoading = false
        model.error = SignInFailure(
            title: "Sign-in page stopped responding",
            detail: "Try loading the page again.",
            failingURL: webView.url
        )
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, Self.isWebURL(url) {
            if Self.isAllowedHost(url.host ?? "") {
                webView.load(navigationAction.request)
            } else {
                openExternalURL(url)
            }
        }
        return nil
    }

    // MARK: Helpers

    private func handleFailure(_ error: Error) {
        model.isLoading = false
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return
        }
        if nsError.domain == "WebKitErrorDomain", nsError.code == 102 {
            return
        }
        let title: String
        let detail: String
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
                 NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                 NSURLErrorDNSLookupFailed:
                title = "Couldn't reach Google"
                detail = "You appear to be offline. Check your connection and try again."
            case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
                 NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
                 NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected,
                 NSURLErrorClientCertificateRequired:
                title = "Secure connection failed"
                detail = "MacLC couldn't make a secure connection to Google."
            default:
                title = "Couldn't load sign-in"
                detail = error.localizedDescription
            }
        } else {
            title = "Couldn't load sign-in"
            detail = error.localizedDescription
        }
        model.isSecure = false
        model.statusText = ""
        model.error = SignInFailure(
            title: title,
            detail: detail,
            failingURL: nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        )
    }

    private static func isWebURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "https" || scheme == "http"
    }

    private static func isAllowedHost(_ host: String) -> Bool {
        MacLCYouTubeCookieStore.hostMatches(host, bases: [
            "google.com", "youtube.com", "gstatic.com", "googleusercontent.com", "youtube-nocookie.com",
        ]) || isRegionalGoogleHost(host)
    }

    private static func isRegionalGoogleHost(_ host: String) -> Bool {
        let labels = host.lowercased().split(separator: ".").map(String.init)
        guard let index = labels.firstIndex(of: "google"), let last = labels.last, last.count == 2 else {
            return false
        }
        let tail = labels.count - index
        if tail == 2 { return true }
        return tail == 3 && (labels[index + 1] == "co" || labels[index + 1] == "com")
    }

    static func makeWebView(coordinator: SignInWebCoordinator) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = safariUserAgent
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        #if os(macOS)
        webView.setAccessibilityLabel("Google sign-in")
        #else
        webView.accessibilityLabel = "Google sign-in"
        #endif
        coordinator.attach(webView: webView)
        return webView
    }

    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
}

// MARK: - Platform Representable

#if os(macOS)
private struct SignInWebView: NSViewRepresentable {
    var model: SignInModel
    var openExternalURL: (URL) -> Void

    func makeCoordinator() -> SignInWebCoordinator {
        SignInWebCoordinator(model: model, openExternalURL: openExternalURL)
    }

    func makeNSView(context: Context) -> WKWebView {
        SignInWebCoordinator.makeWebView(coordinator: context.coordinator)
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        _ = model.retryToken
        context.coordinator.handleRetryIfNeeded()
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: SignInWebCoordinator) {
        coordinator.tearDown()
    }
}
#else
private struct SignInWebView: UIViewRepresentable {
    var model: SignInModel
    var openExternalURL: (URL) -> Void

    func makeCoordinator() -> SignInWebCoordinator {
        SignInWebCoordinator(model: model, openExternalURL: openExternalURL)
    }

    func makeUIView(context: Context) -> WKWebView {
        SignInWebCoordinator.makeWebView(coordinator: context.coordinator)
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        _ = model.retryToken
        context.coordinator.handleRetryIfNeeded()
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: SignInWebCoordinator) {
        coordinator.tearDown()
    }
}
#endif
