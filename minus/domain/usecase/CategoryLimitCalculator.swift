//
//  CategoryLimitCalculator.swift
//  minus
//

import Foundation

/// How a category is tracking against its limit.
enum CategoryLimitPace {
    /// Spending in line with how much of the window has gone by.
    case onTrack
    /// Burning through it faster than the window is passing, or nearly there.
    case ahead
    /// Past the limit.
    case over
}

/// One category's limit and where it stands in the current window.
struct CategoryLimitStatus: Identifiable {
    var id: String { name }
    let name: String
    let limit: CategoryLimit
    let spent: Decimal
    let windowStart: Date
    let windowEnd: Date
    let pace: CategoryLimitPace

    var remaining: Decimal { limit.amount - spent }

    /// How full the limit would be with `pending` added — what the editor
    /// shows while an amount is being typed. Clamped to 0...1 so the bar
    /// stops at full rather than running off.
    func projectedFraction(pending: Decimal? = nil) -> Double {
        guard limit.amount > 0 else { return 1 }
        let total = spent + ((pending.map { $0 > 0 ? $0 : 0 }) ?? 0)
        let ratio = NSDecimalNumber(decimal: total / limit.amount).doubleValue
        return min(max(ratio, 0), 1)
    }

    /// By how much `pending` would push this category past its limit, or nil
    /// if it wouldn't.
    func overBy(pending: Decimal?) -> Decimal? {
        guard let pending, pending > 0 else { return nil }
        let excess = spent + pending - limit.amount
        return excess > 0 ? excess : nil
    }
}

/// Measures each limited category against what has been spent on it in the
/// window its limit covers.
enum CategoryLimitCalculator {
    /// Nearly spent counts as ahead even if the window agrees.
    private static let nearLimitRatio = Decimal(string: "0.9") ?? 0.9
    /// How far ahead of the window's own pace is still "on track".
    private static let paceTolerance = Decimal(string: "0.1") ?? 0.1

    static func statuses(
        of categories: [Category],
        in transactions: [Transaction],
        periodStart: Date,
        periodEnd: Date,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [CategoryLimitStatus] {
        let limited = categories.compactMap { category -> (String, CategoryLimit)? in
            category.limit.map { (category.name, $0) }
        }
        guard !limited.isEmpty else { return [] }

        // Only discretionary spending counts: adjustments move the budget
        // without buying anything, and a recurring charge isn't a choice the
        // limit is meant to curb.
        let spends = transactions.filter {
            !$0.isDeleted && !$0.isAdjustment && !$0.isRecurrent
                && !$0.isIncome && $0.amount > 0
        }

        let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start
            ?? calendar.startOfDay(for: today)

        return limited.map { name, limit in
            let start: Date
            let end: Date
            switch limit.unit {
            case .WEEKLY:
                start = calendar.startOfDay(for: weekStart)
                end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
            case .PERIOD:
                start = calendar.startOfDay(for: periodStart)
                end = calendar.startOfDay(for: periodEnd)
            }

            let spent = spends
                .filter { transaction in
                    guard transaction.categoryName == name else { return false }
                    let day = calendar.startOfDay(for: transaction.createdAt)
                    return day >= start && day <= end
                }
                .reduce(Decimal.zero) { $0 + $1.amount }

            return CategoryLimitStatus(
                name: name,
                limit: limit,
                spent: spent,
                windowStart: start,
                windowEnd: end,
                pace: pace(
                    spent: spent, limit: limit.amount,
                    start: start, end: end, today: today, calendar: calendar
                )
            )
        }
        .sorted { $0.name < $1.name }
    }

    private static func pace(
        spent: Decimal,
        limit: Decimal,
        start: Date,
        end: Date,
        today: Date,
        calendar: Calendar
    ) -> CategoryLimitPace {
        if spent > limit { return .over }
        guard limit > 0 else { return .onTrack }

        let totalDays = max(
            1,
            (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
        )
        let elapsedDays = min(
            max((calendar.dateComponents(
                [.day], from: start, to: calendar.startOfDay(for: today)
            ).day ?? 0) + 1, 1),
            totalDays
        )

        let elapsed = Decimal(elapsedDays) / Decimal(totalDays)
        let used = spent / limit

        return (used >= nearLimitRatio || used > elapsed + paceTolerance) ? .ahead : .onTrack
    }
}
