import Foundation

struct Entitlement: Codable, Equatable {
    static let legacyTrialDays = 30
    private static let secondsPerDay: TimeInterval = 86_400

    var firstOpen: Date = .now
    var proStartedAt: Date?
    var purchasedPro = false
    var trialClaimedAt: Date?
    var trialRevoked = false
    var trialDays = 0

    init(firstOpen: Date = .now, trialDays: Int = 0) {
        self.firstOpen = firstOpen
        self.trialDays = trialDays
    }

    private enum CodingKeys: String, CodingKey {
        case firstOpen, proStartedAt, purchasedPro, trialClaimedAt, trialRevoked, trialDays
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        firstOpen = try values.decode(Date.self, forKey: .firstOpen)
        proStartedAt = try values.decodeIfPresent(Date.self, forKey: .proStartedAt)
        purchasedPro = try values.decodeIfPresent(Bool.self, forKey: .purchasedPro) ?? false
        trialClaimedAt = try values.decodeIfPresent(Date.self, forKey: .trialClaimedAt)
        trialRevoked = try values.decodeIfPresent(Bool.self, forKey: .trialRevoked) ?? false
        trialDays = try values.decodeIfPresent(Int.self, forKey: .trialDays) ?? Self.legacyTrialDays
    }

    var trialStart: Date { proStartedAt ?? firstOpen }
    var trialEnd: Date { trialStart.addingTimeInterval(Double(trialDays) * Self.secondsPerDay) }

    func remainingDays(at now: Date) -> Int {
        guard trialDays > 0, !trialRevoked, now >= trialStart, now < trialEnd else { return 0 }
        return Int(ceil(trialEnd.timeIntervalSince(now) / Self.secondsPerDay))
    }

    func hasPro(at now: Date, free: Bool = Launch.freePeriod) -> Bool {
        free || purchasedPro || remainingDays(at: now) > 0
    }

    mutating func applyTrial(originalDate: Date, revoked: Bool) {
        trialClaimedAt = originalDate
        trialRevoked = revoked
        trialDays = Self.legacyTrialDays
        proStartedAt = min(trialStart, originalDate)
    }
}

enum PremiumFeature: String, Codable, Hashable {
    case year, today, theme, photo, layout, saveImage, shareImage, copyCode, importCode
    case history, statistics, report, advancedReminder
}

enum FreeTier {
    static let historyDays = 7
    static let presetLimit = 3

    static func recentDates<S: Sequence>(_ dates: S, now: Date, calendar: Calendar = .current) -> [Date]
    where S.Element == Date {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: 1 - historyDays, to: today) ?? today
        return dates.filter { $0 >= first }
    }
}
