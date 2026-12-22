/*****************************************************************************
 * MacLCSupport.swift: gifts to MacLC through Buy Me a Coffee and GitHub Sponsors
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

/* The Support MacLC sheet and page (the sidebar's Support MacLC, with the
 * goals gifts pay for), and the rare ask on a title page. Gifts are made on
 * Buy Me a Coffee or GitHub Sponsors, in the donor's own browser (their saved
 * card, Apple Pay or GitHub account, nothing readable by MacLC), as on
 * hazenstudio.com/maclc/donate. Neither service sends an answer back to the
 * app. The totals and goals come from the site's donation server
 * (OZBM/MyResume, support/lib.mjs). */

import AppKit
import Observation
import SwiftUI

// MARK: - Server

private nonisolated enum SupportServer {
    /// MACLC_SUPPORT_SERVER=http://127.0.0.1:<port> (local hosts only) points
    /// the totals at a test server.
    static let testSite: URL? = ProcessInfo.processInfo.environment["MACLC_SUPPORT_SERVER"]
        .flatMap { URL(string: $0) }
        .flatMap { ["127.0.0.1", "localhost"].contains($0.host() ?? "") ? $0 : nil }
    static let site = testSite ?? URL(string: "https://www.hazenstudio.com")!
    static let status = site.appending(path: "api/support/maclc")
}

/// Where gifts are made: Buy Me a Coffee or GitHub Sponsors, in the donor's browser.
nonisolated enum SupportChannel: String, Sendable {
    case coffee
    case github

    var url: URL {
        switch self {
        case .coffee: URL(string: "https://buymeacoffee.com/ozakbm")!
        case .github: URL(string: "https://github.com/sponsors/OZBM")!
        }
    }

    var displayName: String {
        switch self {
        case .coffee: "Buy Me a Coffee"
        case .github: "GitHub Sponsors"
        }
    }
}

nonisolated struct SupportWish: Decodable, Identifiable, Sendable {
    let id: String
    let text: String
    let status: String
}

nonisolated struct SupportStatus: Decodable, Sendable {
    /// Cents.
    let raised: Int
    let supporters: Int
    let wishes: [SupportWish]

    /// Wishes a gift can still back (the server refuses "done").
    var backableWishes: [SupportWish] {
        wishes.filter { ["open", "planned", "building"].contains($0.status) }
    }
}

/// What gifts unlock, in order (README "Support", donation-milestones SVGs).
private nonisolated struct SupportMilestone: Sendable {
    let euros: Int
    let title: String

    static let all = [
        SupportMilestone(euros: 99, title: String(localized: "No more “Open Anyway”: Apple notarisation")),
        SupportMilestone(euros: 400, title: String(localized: "Play on TV out of beta")),
        SupportMilestone(euros: 900, title: String(localized: "A second HDR screen for testing")),
        SupportMilestone(euros: 1_600, title: String(localized: "A full accessibility pass")),
        SupportMilestone(euros: 2_500, title: String(localized: "An app that updates itself")),
    ]

    static func next(after raisedCents: Int) -> SupportMilestone? {
        all.first { $0.euros * 100 > raisedCents }
    }
}

private nonisolated func formatEuros(_ cents: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = "EUR"
    formatter.maximumFractionDigits = cents % 100 == 0 ? 0 : 2
    return formatter.string(from: NSNumber(value: Double(cents) / 100)) ?? "€\(cents / 100)"
}

// MARK: - The gift

@Observable
final class SupportModel {
    var status: SupportStatus?
    /// Which donation service was opened in the browser, if any.
    var openedChannel: SupportChannel?

    var opened: Bool { openedChannel != nil }

    init(initialStatus: SupportStatus? = SupportCenter.cachedStatus) {
        self.status = initialStatus
    }

    func loadStatus() async {
        do {
            var request = URLRequest(url: SupportServer.status, timeoutInterval: 10)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let decoded = try JSONDecoder().decode(SupportStatus.self, from: data)
            status = decoded
            SupportCenter.cachedStatus = decoded
        } catch {
            // Offline: the sheet works without totals.
        }
    }

    func give(via channel: SupportChannel) {
        NSWorkspace.shared.open(channel.url)
        // Neither service reports back to the app: opening either stops the
        // asks for a year, as a gift does (SupportNudge).
        UserDefaults.standard.set(Date.now, forKey: SupportNudge.lastGiftKey)
        openedChannel = channel
    }
}

// MARK: - Pieces shared by the sheet and the pill

/// The heart tile of the sidebar's footer, the sheet and the pill.
private struct HeartTile: View {
    let side: CGFloat

    var body: some View {
        Image(nsImage: MacLCGlyphTile("heart.fill", .systemPink, side, nil))
            .accessibilityHidden(true)
    }
}

private struct MilestoneProgress: View {
    let status: SupportStatus?

    var body: some View {
        let raised = status?.raised ?? 0
        let next = SupportMilestone.next(after: raised) ?? SupportMilestone.all.last!
        let previous = SupportMilestone.all.last { $0.euros < next.euros }?.euros ?? 0
        let fraction = min(1, max(0, Double(raised - previous * 100) / Double((next.euros - previous) * 100)))
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(formatEuros(raised)) raised")
                    .font(.headline)
                Spacer()
                Text(status.map {
                    $0.supporters == 1 ? String(localized: "1 supporter") : String(localized: "\($0.supporters) supporters")
                } ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(LinearGradient(colors: [Color(nsColor: .systemPink), Color(nsColor: .systemOrange)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, proxy.size.width * fraction))
                }
            }
            .frame(height: 8)
            .accessibilityElement()
            .accessibilityLabel("Progress to the next goal")
            .accessibilityValue("\(Int(fraction * 100)) percent")
            Text("Next: \(next.title), at \(formatEuros(next.euros * 100)).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - The sheet

private struct SupportSheet: View {
    @Bindable var model: SupportModel
    let close: () -> Void
    /// In the sidebar page: no Not Now, nothing to close.
    var isPage = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glowing = false

    var body: some View {
        VStack(spacing: 18) {
            header
            MilestoneProgress(status: model.status)
            footer
            buttons
        }
        .padding(28)
        .frame(width: 500)
        .tint(Color(nsColor: .systemPink))
        .task { await model.loadStatus() }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HeartTile(side: 56)
                .shadow(color: Color(nsColor: .systemPink).opacity(glowing ? 0.55 : 0.25),
                        radius: glowing ? 16 : 6)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                        glowing = true
                    }
                }
            Text("Support MacLC")
                .font(.title2.bold())
            Text("MacLC is free, with no ads and no tracking. Gifts pay for what a free app can’t get on its own.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        Text(model.openedChannel.map { String(localized: "Thank you! \($0.displayName) is open in your browser.") }
             ?? String(localized: "Buy Me a Coffee or GitHub Sponsors opens in your browser, where you choose the amount and pay. MacLC never sees your payment details. MacLC is a personal project, so gifts are not tax-deductible."))
            .font(.footnote)
            .foregroundStyle(model.opened ? .secondary : .tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        MacLCGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                if !isPage {
                    Button(model.opened ? String(localized: "Done") : String(localized: "Not Now"), action: close)
                        .keyboardShortcut(.cancelAction)
                        .controlSize(.large)
                        .maclcGlassButton()
                }
                Spacer(minLength: 8)
                Button {
                    model.give(via: .github)
                } label: {
                    Label("Sponsor on GitHub", systemImage: "heart.circle")
                }
                .controlSize(.large)
                .maclcGlassButton()

                Button {
                    model.give(via: .coffee)
                } label: {
                    Label("Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .maclcGlassButton(prominent: true)
            }
        }
    }
}

// MARK: - The page

/// The sidebar's Support MacLC: the gift form, then every goal with where it stands.
private struct SupportPage: View {
    @State private var model = SupportModel()

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                SupportSheet(model: model, close: {}, isPage: true)
                    .maclcGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                SupportGoals(raised: model.status?.raised ?? 0)
                    .frame(width: 500)
                    .maclcGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
    }
}

/// What gifts pay for, in order: reached, next (with its progress), later.
private struct SupportGoals: View {
    let raised: Int

    var body: some View {
        let next = SupportMilestone.next(after: raised)
        VStack(alignment: .leading, spacing: 12) {
            Text("What gifts pay for").font(.title3.bold())
            ForEach(SupportMilestone.all, id: \.euros) { goal in
                let reached = goal.euros * 100 <= raised
                let isNext = goal.euros == next?.euros
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: reached ? "checkmark.circle.fill" : isNext ? "circle.dotted.circle" : "circle")
                        .foregroundStyle(reached ? Color(nsColor: .systemGreen) : isNext ? Color(nsColor: .systemPink) : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(goal.title).font(.body.weight(isNext ? .semibold : .regular))
                        Text(reached ? String(localized: "Reached")
                             : isNext ? String(localized: "\(formatEuros(raised)) of \(formatEuros(goal.euros * 100))")
                             : formatEuros(goal.euros * 100))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Objective-C's way in

@objc(MacLCSupport)
final class SupportCenter: NSObject {
    private static var sheetWindow: NSWindow?
    private static var closeObserver: NSObjectProtocol?
    static var cachedStatus: SupportStatus?

    /// Opens the Support MacLC sheet on `window` (the key window when nil).
    /// `completion` runs when it closes.
    @objc static func presentSheet(in window: NSWindow?, completion: (() -> Void)?) {
        if let sheetWindow {
            if sheetWindow.isVisible || sheetWindow.sheetParent != nil {
                sheetWindow.makeKeyAndOrderFront(nil)
                return
            }
            self.sheetWindow = nil
        }
        let model = SupportModel(initialStatus: cachedStatus)
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView],
                            backing: .buffered, defer: true)
        let parent = window ?? NSApp.keyWindow ?? NSApp.mainWindow
        final class FinishOnce: @unchecked Sendable {
            var done = false
        }
        let token = FinishOnce()
        let finish: @MainActor @Sendable () -> Void = {
            guard !token.done else { return }
            token.done = true
            cachedStatus = model.status ?? cachedStatus
            if let observer = closeObserver {
                NotificationCenter.default.removeObserver(observer)
                closeObserver = nil
            }
            sheetWindow = nil
            completion?()
        }
        let close: () -> Void = { [weak panel] in
            guard let panel else { return }
            if let sheetParent = panel.sheetParent {
                sheetParent.endSheet(panel)
            } else {
                panel.close()
                finish()
            }
        }
        panel.contentViewController = NSHostingController(
            rootView: SupportSheet(model: model, close: close))
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        sheetWindow = panel
        if let parent {
            parent.beginSheet(panel) { _ in
                finish()
            }
        } else {
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: panel,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated { finish() }
            }
            panel.center()
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// Called when a film or series page opens: counts it and answers whether
    /// to suggest a gift there. MACLC_SUPPORT_PROMPT=1 always answers yes.
    static func shouldAskForTitle() -> Bool {
        if ProcessInfo.processInfo.environment["MACLC_SUPPORT_PROMPT"] == "1" { return true }
        return SupportNudge.titleDidOpen(.standard, now: .now, roll: .random(in: 0..<1))
    }

    /// The sidebar's Support MacLC page.
    static func page() -> some View {
        SupportPage()
    }

    /// Settings ▸ Interface: "Suggest supporting MacLC now and then".
    @objc static var askingEnabled: Bool {
        get { UserDefaults.standard.object(forKey: SupportNudge.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: SupportNudge.enabledKey) }
    }

    /// The rules of `shouldAskForFilm`, checked on a throwaway defaults suite.
    @objc static func selfCheck() -> Bool {
        SupportNudge.selfCheck()
    }

    /// The sidebar footer and the menu item: a template symbol, as Liquid
    /// Glass sidebars and menus draw them.
    @objc static func sidebarSymbol() -> NSImage {
        NSImage(systemSymbolName: "heart.fill", accessibilityDescription: "Support MacLC")!
    }
}
