//
//  PeriodKey.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import Foundation

enum PeriodMappingNode: String {
    case activeBucket
    case calendarBucket
}

struct PeriodKey: Identifiable {
    let id: UUID
    let startDate: Date
    let endDate: Date?
    let mappingNode: PeriodMappingNode
    let totalBudget: Decimal
    let currency: String
    let remainingStrategy: RemainingBudgetStrategy
    let periodType: BudgetPeriod
    let daysInPeriod: Int
    let carryOverAmount: Decimal
    let externalId: String?
    let dailyMode: DailyBudgetMode
    /// `ASK_ME` only: what the user chose for each past day's surplus, keyed by
    /// `PeriodKey.dayKey(_:)`. Days absent from this map are still undecided.
    let surplusDecisions: [String: DailySurplusDecision]

    init(
        id: UUID,
        startDate: Date,
        endDate: Date?,
        mappingNode: PeriodMappingNode,
        totalBudget: Decimal,
        currency: String,
        remainingStrategy: RemainingBudgetStrategy,
        periodType: BudgetPeriod,
        daysInPeriod: Int,
        carryOverAmount: Decimal = 0,
        externalId: String? = nil,
        dailyMode: DailyBudgetMode = .DYNAMIC,
        surplusDecisions: [String: DailySurplusDecision] = [:]
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.mappingNode = mappingNode
        self.totalBudget = totalBudget
        self.currency = currency
        self.remainingStrategy = remainingStrategy
        self.periodType = periodType
        self.daysInPeriod = daysInPeriod
        self.carryOverAmount = carryOverAmount
        self.externalId = externalId
        self.dailyMode = dailyMode
        self.surplusDecisions = surplusDecisions
    }
}

extension PeriodKey {
    var effectiveEndDate: Date { effectiveEndDate(asOf: Date()) }

    func effectiveEndDate(asOf referenceDate: Date) -> Date {
        // An open period's horizon rolls with today, so everything scoped to
        // "this period" — the heatmap, the analytics range, the reserve window
        // — keeps covering what has actually happened.
        if periodType == .open {
            return Swift.max(endDate ?? referenceDate, referenceDate)
        }

        if let endDate { return endDate }
        // `daysInPeriod` is this period's already-resolved length. Routing
        // through BudgetSettings would re-apply its create-time rule of
        // rounding a requested length up to the period type's minimum, so a
        // 14-day monthly period would report a 30-day span — contradicting the
        // same `daysInPeriod` that windowDays(for:) and the daily-rate math use.
        let days = Swift.max(1, daysInPeriod)
        return Calendar.current.date(byAdding: .day, value: days - 1, to: startDate) ?? startDate
    }

    /// The last second of `date`'s day. A period includes its whole final day,
    /// so its end is stored as this rather than whatever time the picker held.
    static func endOfDay(_ date: Date, calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { return date }
        return nextDay.addingTimeInterval(-1)
    }

    /// Whether the period is three days or less from its last day. An open
    /// budget never ends.
    func isEnding(asOf referenceDate: Date = Date()) -> Bool {
        guard periodType != .open else { return false }
        let calendar = Calendar.current
        let daysLeft = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: referenceDate),
            to: calendar.startOfDay(for: effectiveEndDate(asOf: referenceDate))
        ).day ?? 0
        return daysLeft <= 3
    }

    /// How many days the pill's window covers, never more than the period itself.
    func windowDays(for mode: BudgetPeriod) -> Int {
        let totalDays = max(1, daysInPeriod)

        let multiplier: Int
        switch mode {
        case .daily: multiplier = 1
        case .weekly: multiplier = 7
        case .biweekly: multiplier = 14
        // Both cover the whole period: `monthly` because that is what the
        // period is, `open` because an open budget shows its balance rather
        // than a slice of it.
        case .monthly, .open: multiplier = totalDays
        }
        return min(multiplier, totalDays)
    }

    /// Whether `referenceDate` still falls inside the period's opening window —
    /// the only one an `ADD_TO_FIRST_DAY` carry-over is paid out in.
    func isFirstWindow(for mode: BudgetPeriod, referenceDate: Date = Date()) -> Bool {
        let calendar = Calendar.current
        let daysSinceStart = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: startDate),
            to: calendar.startOfDay(for: referenceDate)
        ).day ?? 0
        return daysSinceStart >= 0 && daysSinceStart < windowDays(for: mode)
    }

    /// `carriedIn` is money that has accumulated into *today* (the
    /// `CARRY_OVER` pot, or an `ASK_ME` carry decision). It is added once rather
    /// than multiplied by the window, since it isn't a per-day rate.
    func splitAmount(
        for mode: BudgetPeriod,
        dailyRate: Decimal,
        carriedIn: Decimal = 0,
        referenceDate: Date = Date()
    ) -> Decimal {
        let bonus = isFirstWindow(for: mode, referenceDate: referenceDate) ? carryOverAmount : 0
        return dailyRate * Decimal(windowDays(for: mode)) + carriedIn + bonus
    }

    // MARK: - Surplus decision storage

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        Self.dayKeyFormatter.string(from: calendar.startOfDay(for: date))
    }

    static func decodeSurplusDecisions(_ raw: String?) -> [String: DailySurplusDecision] {
        guard let raw, !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let pairs = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return pairs.compactMapValues(DailySurplusDecision.init(rawValue:))
    }

    static func encodeSurplusDecisions(_ decisions: [String: DailySurplusDecision]) -> String? {
        guard !decisions.isEmpty else { return nil }
        let pairs = decisions.mapValues(\.rawValue)
        guard let data = try? JSONEncoder().encode(pairs) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static let dayKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}
