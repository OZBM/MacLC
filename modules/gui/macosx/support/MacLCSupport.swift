/*****************************************************************************
 * MacLCSupport.swift: gifts to MacLC through PayPal, and the occasional ask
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
 * goals gifts pay for), and the rare ask on a title page. The money goes through the site's donation server (OZBM/MyResume,
 * support/lib.mjs), the same one as hazenstudio.com/maclc/donate, so totals,
 * supporters and wishes are shared: the app asks for a PayPal order
 * (source "app"), opens PayPal's own page in a system browser sheet
 * (ASWebAuthenticationSession: the real paypal.com, the donor's saved
 * sign-in, nothing readable by MacLC), and PayPal returns to the server,
 * which captures the gift and redirects to maclc://support/paid|cancelled|failed.
 * A server without that path answers "unknown payment button": the website
 * opens instead. */

import AppKit
import AuthenticationServices
import Observation
import SwiftUI

// MARK: - Server

private nonisolated enum SupportServer {
    /// MACLC_SUPPORT_SERVER=http://127.0.0.1:<port> (local hosts only) points
    /// the sheet at a test server whose approval page stands in for PayPal's.
    static let testSite: URL? = ProcessInfo.processInfo.environment["MACLC_SUPPORT_SERVER"]
        .flatMap { URL(string: $0) }
        .flatMap { ["127.0.0.1", "localhost"].contains($0.host() ?? "") ? $0 : nil }
    static let site = testSite ?? URL(string: "https://www.hazenstudio.com")!
    static let status = site.appending(path: "api/support/maclc")
    static let order = site.appending(path: "api/support/order")
    static let donatePage = site.appending(path: "maclc/donate/")
    static let callbackScheme = "maclc"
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

private nonisolated struct SupportOrder: Decodable, Sendable {
    let orderId: String?
    let approveUrl: URL?
    let error: String?
}

/// What gifts unlock, in order (README "Support", donation-milestones SVGs).
private nonisolated struct SupportMilestone: Sendable {
    let euros: Int
    let title: String

    static let all = [
        SupportMilestone(euros: 99, title: "No more “Open Anyway”: Apple notarisation"),
        SupportMilestone(euros: 400, title: "Play on TV out of beta"),
        SupportMilestone(euros: 900, title: "A second HDR screen for testing"),
        SupportMilestone(euros: 1_600, title: "A full accessibility pass"),
        SupportMilestone(euros: 2_500, title: "An app that updates itself"),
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
    enum Phase: Equatable {
        case choosing
        case starting
        case inPayPal
        case thanked(cents: Int)
        case failed(String)
    }

    static let presets = [5, 15, 30, 99]

    var status: SupportStatus?
    var phase: Phase = .choosing
    var preset: Int? = 15
    var otherAmount = ""
    var wish = ""
    var backedWish: String?
    var name = ""
    var showsExtras = false

    @ObservationIgnored private var session: ASWebAuthenticationSession?
    @ObservationIgnored private var anchor: SupportAnchor?

    /// The chosen amount in cents, nil when the custom one is not 1 to 1,000 €.
    var cents: Int? {
        if let preset { return preset * 100 }
        let typed = otherAmount.replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Double(typed), value.isFinite else { return nil }
        let cents = Int((value * 100).rounded())
        return (100...100_000).contains(cents) ? cents : nil
    }

    func loadStatus() async {
        do {
            var request = URLRequest(url: SupportServer.status, timeoutInterval: 10)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            status = try JSONDecoder().decode(SupportStatus.self, from: data)
        } catch {
            // Offline: the sheet works without totals.
        }
    }

    func donate(from window: NSWindow?) async {
        guard let cents, phase != .starting, phase != .inPayPal else { return }
        phase = .starting
        var body: [String: Any] = ["project": "maclc", "cents": cents, "source": "app"]
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { body["name"] = trimmedName }
        if let backedWish {
            body["wishId"] = backedWish
        } else {
            let trimmedWish = wish.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedWish.isEmpty { body["wish"] = trimmedWish }
        }
        do {
            var request = URLRequest(url: SupportServer.order, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, _) = try await URLSession.shared.data(for: request)
            let order = try JSONDecoder().decode(SupportOrder.self, from: data)
            let host = order.approveUrl?.host()?.lowercased() ?? ""
            // PayPal itself over HTTPS ("evilpaypal.com" must not pass), or the local test server.
            if let approveUrl = order.approveUrl,
               (approveUrl.scheme == "https" && (host == "paypal.com" || host.hasSuffix(".paypal.com")))
                || (SupportServer.testSite != nil && host == SupportServer.testSite?.host()) {
                openPayPal(approveUrl, window: window)
            } else if order.error == "unknown payment button" {
                // A server without the app's path yet: the website takes the gift.
                NSWorkspace.shared.open(SupportServer.donatePage)
                phase = .choosing
            } else {
                phase = .failed(order.error.map { $0.prefix(1).uppercased() + $0.dropFirst() }
                                ?? "PayPal could not start the payment. Try again in a moment.")
            }
        } catch {
            phase = .failed("MacLC could not reach the donation server. Check your connection and try again.")
        }
    }

    private func openPayPal(_ url: URL, window: NSWindow?) {
        let session = ASWebAuthenticationSession(url: url,
                                                 callback: .customScheme(SupportServer.callbackScheme)) {
            @Sendable [weak self] callback, error in
            Task { @MainActor in self?.finish(callback, error: error) }
        }
        let anchor = SupportAnchor(window: window ?? NSApp.keyWindow ?? NSWindow())
        session.presentationContextProvider = anchor
        // The donor's own PayPal sign-in and saved cards (a test server gets
        // no shared cookies, and so no consent alert).
        session.prefersEphemeralWebBrowserSession = SupportServer.testSite != nil
        self.session = session
        self.anchor = anchor
        phase = .inPayPal
        if !session.start() {
            self.session = nil
            NSWorkspace.shared.open(SupportServer.donatePage)
            phase = .choosing
        }
    }

    private func finish(_ callback: URL?, error: Error?) {
        session = nil
        anchor = nil
        guard let callback, callback.host() == "support" else {
            // Closed by the donor (ASWebAuthenticationSessionError.canceledLogin) or no answer.
            phase = .choosing
            return
        }
        let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch callback.lastPathComponent {
        case "paid":
            let paid = Int(query.first { $0.name == "cents" }?.value ?? "") ?? cents ?? 0
            UserDefaults.standard.set(Date.now, forKey: SupportNudge.lastGiftKey)
            phase = .thanked(cents: paid)
            Task { await loadStatus() }
        case "failed":
            let message = query.first { $0.name == "error" }?.value ?? "the payment did not go through"
            phase = .failed(message.prefix(1).uppercased() + message.dropFirst())
        default:
            phase = .choosing
        }
    }

    func cancelPayPal() {
        session?.cancel()
        session = nil
        anchor = nil
        phase = .choosing
    }
}

private final class SupportAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    let window: NSWindow

    init(window: NSWindow) {
        self.window = window
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window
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
                Text(status.map { $0.supporters == 1 ? "1 supporter" : "\($0.supporters) supporters" } ?? " ")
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
    let window: () -> NSWindow?
    let close: () -> Void
    /// In the sidebar page: no Not Now, nothing to close.
    var isPage = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glowing = false

    var body: some View {
        VStack(spacing: 18) {
            header
            switch model.phase {
            case .thanked(let cents):
                ThanksView(cents: cents, status: model.status)
            default:
                MilestoneProgress(status: model.status)
                amountPicker
                extras
                footer
            }
            buttons
        }
        .padding(28)
        .frame(width: 460)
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

    private var amountPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose an amount")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(SupportModel.presets, id: \.self) { value in
                    AmountChip(title: formatEuros(value * 100), selected: model.preset == value) {
                        model.preset = value
                    }
                }
                AmountChip(title: "Other", selected: model.preset == nil) {
                    model.preset = nil
                }
            }
            if model.preset == nil {
                TextField("Amount in euros, 1 to 1,000", text: $model.otherAmount)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { donate() }
            }
        }
    }

    @ViewBuilder private var extras: some View {
        DisclosureGroup("Add a wish or your name", isExpanded: $model.showsExtras) {
            VStack(alignment: .leading, spacing: 8) {
                if let wishes = model.status?.backableWishes, !wishes.isEmpty {
                    Picker("Wish", selection: $model.backedWish) {
                        Text("Write my own").tag(String?.none)
                        ForEach(wishes) { wish in
                            Text(wish.text).lineLimit(1).tag(String?.some(wish.id))
                        }
                    }
                }
                if model.backedWish == nil {
                    TextField("What should MacLC do next?", text: $model.wish, axis: .vertical)
                        .lineLimit(1...3)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: model.wish) { _, text in
                            if text.count > 280 { model.wish = String(text.prefix(280)) }
                        }
                }
                TextField("Name for the thank-you wall", text: $model.name)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: model.name) { _, text in
                        if text.count > 40 { model.name = String(text.prefix(40)) }
                    }
            }
            .padding(.top, 6)
        }
        .font(.subheadline)
    }

    @ViewBuilder private var footer: some View {
        switch model.phase {
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(Color(nsColor: .systemOrange))
                .frame(maxWidth: .infinity, alignment: .leading)
        case .inPayPal:
            Label("Finish in the PayPal window.", systemImage: "lock.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        default:
            Text("PayPal opens in a secure window and MacLC never sees your payment details. MacLC is a personal project, so gifts are not tax-deductible.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var buttons: some View {
        if case .thanked = model.phase {
            Button("Done", action: close)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
        } else {
            VStack(spacing: 10) {
                HStack {
                    if !isPage || model.phase == .inPayPal {
                        Button(model.phase == .inPayPal ? "Cancel" : "Not Now") {
                            if model.phase == .inPayPal { model.cancelPayPal() } else { close() }
                        }
                        .keyboardShortcut(.cancelAction)
                        .controlSize(.large)
                    }
                    Spacer()
                    Button(action: donate) {
                        HStack(spacing: 6) {
                            if model.phase == .starting || model.phase == .inPayPal {
                                ProgressView().controlSize(.small)
                            }
                            Text(model.cents.map { "Donate \(formatEuros($0)) with PayPal" } ?? "Donate with PayPal")
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.cents == nil || model.phase == .starting || model.phase == .inPayPal)
                }
                Button("Card, Apple Pay or crypto? Use the website") {
                    NSWorkspace.shared.open(SupportServer.donatePage)
                }
                .buttonStyle(.link)
                .font(.subheadline)
            }
        }
    }

    private func donate() {
        Task { await model.donate(from: window()) }
    }
}

private struct AmountChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 32)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background {
                    if selected {
                        Capsule().fill(Color(nsColor: .systemPink).gradient)
                    } else {
                        Capsule().strokeBorder(.quaternary, lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ThanksView: View {
    let cents: Int
    let status: SupportStatus?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = false

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                if !reduceMotion {
                    ForEach(0..<10, id: \.self) { index in
                        let angle = Double(index) / 10 * 2 * .pi
                        Image(systemName: "heart.fill")
                            .font(.system(size: index.isMultiple(of: 2) ? 12 : 9))
                            .foregroundStyle(Color(nsColor: index.isMultiple(of: 3) ? .systemOrange : .systemPink))
                            .offset(x: burst ? cos(angle) * 64 : 0, y: burst ? sin(angle) * 44 : 0)
                            .opacity(burst ? 0 : 1)
                    }
                }
                Image(systemName: "heart.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Color(nsColor: .systemPink).gradient)
                    .symbolEffect(.bounce, value: burst)
            }
            .frame(height: 96)
            .onAppear {
                withAnimation(.easeOut(duration: 1.1)) { burst = true }
            }
            Text("Thank you!")
                .font(.title3.bold())
            Text(thanksLine)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var thanksLine: String {
        guard let status, let next = SupportMilestone.next(after: status.raised) else {
            return "Your \(formatEuros(cents)) gift arrived. It goes straight into MacLC."
        }
        return "Your \(formatEuros(cents)) gift arrived. MacLC is at \(formatEuros(status.raised)) of \(formatEuros(next.euros * 100)) for the next goal."
    }
}

// MARK: - The page

/// The sidebar's Support MacLC: the gift form, then every goal with where it stands.
private struct SupportPage: View {
    @State private var model = SupportModel()

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                SupportSheet(model: model, window: { MacLCShellHost.shared.window },
                             close: { model.phase = .choosing }, isPage: true)
                    .maclcGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                SupportGoals(raised: model.status?.raised ?? 0)
                    .frame(width: 460)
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
                        Text(reached ? "Reached" : isNext ? "\(formatEuros(raised)) of \(formatEuros(goal.euros * 100))" : formatEuros(goal.euros * 100))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Objective-C's way in

@objc(MacLCSupport)
final class SupportCenter: NSObject {
    private static var sheetWindow: NSWindow?
    private static var lastStatus: SupportStatus?

    /// Opens the Support MacLC sheet on `window` (the key window when nil).
    /// `completion` runs when it closes.
    @objc static func presentSheet(in window: NSWindow?, completion: (() -> Void)?) {
        if let sheetWindow {
            sheetWindow.makeKeyAndOrderFront(nil)
            return
        }
        let model = SupportModel()
        model.status = lastStatus
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView],
                            backing: .buffered, defer: true)
        let parent = window ?? NSApp.keyWindow ?? NSApp.mainWindow
        let close: () -> Void = { [weak panel] in
            guard let panel else { return }
            lastStatus = model.status ?? lastStatus
            if let parent = panel.sheetParent { parent.endSheet(panel) } else { panel.close() }
            sheetWindow = nil
            completion?()
        }
        panel.contentViewController = NSHostingController(
            rootView: SupportSheet(model: model, window: { [weak panel] in panel }, close: close))
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        sheetWindow = panel
        if let parent {
            parent.beginSheet(panel)
        } else {
            panel.center()
            panel.makeKeyAndOrderFront(nil)
        }
        // MACLC_DEBUG_SUPPORT=donate (with MACLC_SUPPORT_SERVER) presses Donate.
        if ProcessInfo.processInfo.environment["MACLC_DEBUG_SUPPORT"] == "donate", SupportServer.testSite != nil {
            Task {
                try? await Task.sleep(for: .seconds(2))
                await model.donate(from: panel)
            }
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
