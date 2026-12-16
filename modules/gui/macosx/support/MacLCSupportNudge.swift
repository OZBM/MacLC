/*****************************************************************************
 * MacLCSupportNudge.swift: when MacLC asks for a gift, and when it does not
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

// MARK: - When to ask

/// Asks now and then when a film or series page opens, never at every one: not
/// in the first three days nor the first three pages, then at most once a week
/// and every fourth page, and even then only two times in five; three times in
/// all, ever. Never for a year after Buy Me a Coffee or GitHub Sponsors was opened from the app, never when
/// switched off in Settings.
nonisolated enum SupportNudge {
    static let enabledKey = "MacLCSupportPromptEnabled"
    static let firstSeenKey = "MacLCSupportFirstSeen"
    static let filmsKey = "MacLCSupportFilms"
    static let filmsSinceAskKey = "MacLCSupportFilmsSinceAsk"
    static let lastAskKey = "MacLCSupportLastAsk"
    static let lastGiftKey = "MacLCSupportLastGift"
    static let asksKey = "MacLCSupportAsks"
    static let maxAsks = 3

    private static let day: TimeInterval = 86_400

    /// Counts one title page and answers whether to ask now. `roll` is in 0..<1.
    static func titleDidOpen(_ defaults: UserDefaults, now: Date, roll: Double) -> Bool {
        guard defaults.object(forKey: enabledKey) as? Bool ?? true else { return false }
        let firstSeen = defaults.object(forKey: firstSeenKey) as? Date ?? now
        defaults.set(firstSeen, forKey: firstSeenKey)
        let films = defaults.integer(forKey: filmsKey) + 1
        defaults.set(films, forKey: filmsKey)
        let sinceAsk = defaults.integer(forKey: filmsSinceAskKey) + 1
        defaults.set(sinceAsk, forKey: filmsSinceAskKey)

        guard defaults.integer(forKey: asksKey) < maxAsks else { return false }
        if let gift = defaults.object(forKey: lastGiftKey) as? Date,
           now.timeIntervalSince(gift) < 365 * day { return false }
        guard films > 3, now.timeIntervalSince(firstSeen) >= 3 * day else { return false }
        if let lastAsk = defaults.object(forKey: lastAskKey) as? Date {
            guard now.timeIntervalSince(lastAsk) >= 7 * day, sinceAsk >= 4 else { return false }
        }
        guard roll < 0.4 else { return false }
        defaults.set(now, forKey: lastAskKey)
        defaults.set(0, forKey: filmsSinceAskKey)
        defaults.set(defaults.integer(forKey: asksKey) + 1, forKey: asksKey)
        return true
    }

    /// The rules above, on a throwaway suite (MacLCSupport.selfCheck runs it).
    static func selfCheck() -> Bool {
        let suite = "MacLCSupportNudgeSelfCheck"
        guard let defaults = UserDefaults(suiteName: suite) else { return false }
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func film(_ days: Double, roll: Double = 0) -> Bool {
            titleDidOpen(defaults, now: start.addingTimeInterval(days * day), roll: roll)
        }
        // A new user watching four films on day 0: too early.
        for _ in 0..<4 where film(0) { return false }
        defaults.removePersistentDomain(forName: suite)
        // Three days have passed but only three films: no. The fourth with an
        // unlucky roll: no. The fifth: ask.
        guard !film(0), !film(5), !film(5.2), !film(5.4, roll: 0.9), film(5.6) else { return false }
        // Four films in the following two days: still within the week.
        guard !film(6), !film(6.5), !film(7), !film(7.5) else { return false }
        // A week later, more than four films since: ask again.
        guard film(12.7) else { return false }
        // A week has passed but fewer than four films since: no, then yes.
        guard !film(20), !film(20.5), !film(21), film(21.5) else { return false }
        // Three asks made: never again, however many pages and weeks.
        for days in stride(from: 30.0, through: 400, by: 10) where film(days) || film(days + 0.5) { return false }
        // A gift in the app: silence for a year, then asks resume (while
        // fewer than three were made).
        defaults.set(1, forKey: asksKey)
        defaults.set(start.addingTimeInterval(410 * day), forKey: lastGiftKey)
        for days in stride(from: 420.0, through: 770, by: 10) where film(days) { return false }
        guard film(780) else { return false }
        // Switched off in Settings: never, however many films and weeks.
        defaults.set(false, forKey: enabledKey)
        for days in stride(from: 800.0, through: 900, by: 10) where film(days) { return false }
        return true
    }
}
