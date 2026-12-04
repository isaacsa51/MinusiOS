//
//  RecurringExpenseCalculator.swift
//  minus
//

import Foundation

/// The arithmetic behind the subscriptions screen.
///
/// The date work is not here: `RecurrenceSchedule` already projects a template
/// onto the days it falls due on, clamping a day-31 charge to short months,
/// honouring the end date and treating `ONCE` as a single date. Everything
/// below either defers to it or does maths it can't.
enum RecurringExpenseCalculator {
    /// A charge's share of a month, so cycles of different lengths can be
    /// added up into one "this is what I'm committed to" figure.
    ///
    /// The multipliers are the Android app's, to the digit: changing them
    /// would make the same subscriptions report different monthly totals on
    /// the two platforms.
    static func monthlyEquivalent(of transactions: [Transaction]) -> Decimal {
        let total = transactions.reduce(Decimal.zero) { running, transaction in
            guard let frequency = transaction.recurrentFrequency else { return running }
            return running + transaction.amount * multiplier(for: frequency)
        }

        var rounded = Decimal()
        var mutable = total
        NSDecimalRound(&rounded, &mutable, 2, .plain)
        return rounded
    }

    private static func multiplier(for frequency: RecurrentFrequency) -> Decimal {
        switch frequency {
        // A single scheduled charge is not a commitment that repeats.
        case .ONCE: return 0
        case .DAILY: return Decimal(string: "30.44") ?? 30
        case .WEEKLY: return Decimal(string: "4.33") ?? 4
        case .BIWEEKLY: return Decimal(string: "2.17") ?? 2
        case .MONTHLY: return 1
        }
    }

    /// Whether this charge falls due on `day`.
    static func isDue(
        _ transaction: Transaction,
        on day: Date,
        calendar: Calendar = .current
    ) -> Bool {
        !chargeDates(for: transaction, from: day, through: day, calendar: calendar).isEmpty
    }

    /// Every day in `from...through` this charge falls due on.
    static func chargeDates(
        for transaction: Transaction,
        from: Date,
        through: Date,
        calendar: Calendar = .current
    ) -> [Date] {
        guard let frequency = transaction.recurrentFrequency, !transaction.isDeleted else { return [] }

        return RecurrenceSchedule.occurrences(
            frequency: frequency,
            anchor: transaction.createdAt,
            recurrentEndDate: transaction.recurrentEndDate,
            subscriptionDay: transaction.subscriptionDay,
            from: from,
            through: through,
            calendar: calendar
        )
    }

    /// Ceiling on the walk forward. A year is past any real cycle, and it
    /// keeps the search bounded when everything in sight is already resolved.
    private static let nextChargeHorizonDays = 370

    /// The first charge date from `today` on that nobody has paid or skipped.
    ///
    /// `resolvedDays` is keyed by the template's `clientGeneratedId`, the id
    /// the occurrence store uses.
    static func nextUnresolvedChargeDate(
        for transaction: Transaction,
        resolvedDays: [String: Set<Date>],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        let startOfToday = calendar.startOfDay(for: today)
        guard let horizon = calendar.date(
            byAdding: .day, value: nextChargeHorizonDays, to: startOfToday
        ) else { return nil }

        let resolved = resolvedDays[transaction.clientGeneratedId] ?? []
        return chargeDates(
            for: transaction, from: startOfToday, through: horizon, calendar: calendar
        ).first { !resolved.contains($0) }
    }

    /// Resolved occurrence dates by charge, in the shape the lookup above
    /// wants.
    static func resolvedDays(
        from occurrences: [RecurrentOccurrence],
        calendar: Calendar = .current
    ) -> [String: Set<Date>] {
        var resolved: [String: Set<Date>] = [:]
        for occurrence in occurrences {
            resolved[occurrence.transactionExternalId, default: []]
                .insert(calendar.startOfDay(for: occurrence.occurrenceDate))
        }
        return resolved
    }

    /// The charges still running on `day`: not deleted, and not already past
    /// their end date.
    static func active(
        in transactions: [Transaction],
        on day: Date,
        calendar: Calendar = .current
    ) -> [Transaction] {
        let today = calendar.startOfDay(for: day)
        return transactions.filter { transaction in
            guard transaction.recurrentFrequency != nil, !transaction.isDeleted else { return false }
            guard let endDate = transaction.recurrentEndDate else { return true }
            return calendar.startOfDay(for: endDate) >= today
        }
    }
}
