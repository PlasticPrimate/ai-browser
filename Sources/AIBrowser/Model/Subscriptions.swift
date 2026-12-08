import Foundation
import CoreGraphics

/// What the owner pays for one AI. Typed in by hand: the AI sites don't expose billing.
struct AIPlan: Codable, Equatable {
    var name: String = ""
    var monthlyPrice: Double = 0
    /// Day of the month the plan renews (1–31), if known.
    var renewalDay: Int?
    /// Set when this AI is covered by another AI's plan (e.g. AI Studio inside Google AI Pro).
    var includedIn: UUID?
    var cancelled = false

    /// The next renewal date on or after `now`, clamped to short months.
    func nextRenewal(after now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let day = renewalDay, !cancelled, includedIn == nil else { return nil }
        let today = calendar.startOfDay(for: now)
        for offset in 0...1 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: today),
                  let range = calendar.range(of: .day, in: .month, for: month) else { continue }
            var c = calendar.dateComponents([.year, .month], from: month)
            c.day = min(day, range.count)
            if let date = calendar.date(from: c), date >= today { return date }
        }
        return nil
    }

    /// Starting plans for the built-in AIs (the owner's own setup). Everything is editable.
    static let defaults: [UUID: AIPlan] = {
        let chatGPT = UUID(uuidString: "A1B20000-0000-0000-0000-000000000001")!
        let claude = UUID(uuidString: "A1B20000-0000-0000-0000-000000000002")!
        let antigravity = UUID(uuidString: "A1B20000-0000-0000-0000-000000000003")!
        let grok = UUID(uuidString: "A1B20000-0000-0000-0000-000000000004")!
        let aiStudio = UUID(uuidString: "A1B20000-0000-0000-0000-000000000005")!
        return [
            chatGPT: AIPlan(name: "Plus", monthlyPrice: 20),
            claude: AIPlan(name: "Pro", monthlyPrice: 20),
            antigravity: AIPlan(name: "Google AI Pro", monthlyPrice: 19.99),
            aiStudio: AIPlan(includedIn: antigravity),
            grok: AIPlan(name: "SuperGrok", monthlyPrice: 0, cancelled: true),
        ]
    }()
}

/// Seconds each AI was on screen, per calendar month. Counted only while the app is in front,
/// the AI is the visible tab, and the person has touched the mouse or keyboard in the last 5 minutes.
struct UsageLog {
    private static let key = "usage.v1"
    /// "2026-12" -> site UUID string -> seconds
    private(set) var months: [String: [String: Double]]

    init() {
        months = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: [String: Double]]) ?? [:]
    }

    static func monthKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    mutating func add(_ seconds: Double, for siteID: UUID, at date: Date = Date()) {
        let m = Self.monthKey(date)
        months[m, default: [:]][siteID.uuidString, default: 0] += seconds
    }

    func seconds(for siteID: UUID, in date: Date = Date()) -> Double {
        months[Self.monthKey(date)]?[siteID.uuidString] ?? 0
    }

    mutating func removeSite(_ siteID: UUID) {
        for m in months.keys { months[m]?.removeValue(forKey: siteID.uuidString) }
    }

    func save() {
        UserDefaults.standard.set(months, forKey: Self.key)
    }

    /// Seconds since the last mouse, keyboard or trackpad input anywhere on the Mac.
    static var systemIdleSeconds: Double {
        guard let any = CGEventType(rawValue: UInt32.max) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }
}
