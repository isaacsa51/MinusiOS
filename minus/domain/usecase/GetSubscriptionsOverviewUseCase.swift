//
//  GetSubscriptionsOverviewUseCase.swift
//  minus
//

import Foundation

class GetSubscriptionsOverviewUseCase {
    /// How far ahead "due soon" reaches, matching Android.
    private static let dueSoonWindowDays = 7
    private let transactionRepository: TransactionRepository
    private let periodRepository: PeriodRepository
    private let occurrenceRepository: RecurrentOccurrenceRepository

    init(
        transactionRepository: TransactionRepository,
        periodRepository: PeriodRepository,
        occurrenceRepository: RecurrentOccurrenceRepository
    ) {
        self.transactionRepository = transactionRepository
        self.periodRepository = periodRepository
        self.occurrenceRepository = occurrenceRepository
    }

    func execute(
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> SubscriptionsOverview {
        let today = calendar.startOfDay(for: referenceDate)
        let period = try await periodRepository.getActivePeriod()
        let isOpen = period?.periodType == .open
        let (periodStart, periodEnd) = window(
            for: period, referenceDate: referenceDate, today: today, calendar: calendar
        )

        let active = RecurringExpenseCalculator.active(
            in: try await transactionRepository.getAllTransactions(),
            on: today,
            calendar: calendar
        )

        guard !active.isEmpty else {
            return SubscriptionsOverview.empty(periodStart: periodStart, periodEnd: periodEnd)
        }

        // Resolved occurrences are keyed the way the store keys them: the
        // template's shared id, and the day — never the status, so a skipped
        // occurrence counts as dealt with just like a paid one.
        let resolved = try await resolvedDays(calendar: calendar)

        let charges = chargesByDay(
            active: active,
            resolved: resolved,
            periodStart: periodStart,
            periodEnd: periodEnd,
            today: today,
            calendar: calendar
        )

        let (dueSoon, upcoming) = splitUpcoming(
            active: active, resolved: resolved, today: today, calendar: calendar
        )

        let nextChargeDate = (dueSoon.first ?? upcoming.first)?.nextChargeDate

        return SubscriptionsOverview(
            activeCount: active.count,
            categoryNames: categoryNames(of: active),
            monthlyTotal: RecurringExpenseCalculator.monthlyEquivalent(of: active),
            monthlyTotalByFrequency: Dictionary(
                uniqueKeysWithValues: RecurrentFrequency.allCases.map { frequency in
                    (
                        frequency,
                        RecurringExpenseCalculator.monthlyEquivalent(
                            of: active.filter { $0.recurrentFrequency == frequency }
                        )
                    )
                }
            ),
            dueSoon: dueSoon,
            upcoming: upcoming,
            daysUntilNextCharge: nextChargeDate.map {
                calendar.dateComponents([.day], from: today, to: $0).day ?? 0
            },
            periodStart: periodStart,
            periodEnd: periodEnd,
            isOpenPeriod: isOpen,
            chargesByDay: charges,
            periodBudgetTotal: period?.totalBudget ?? 0,
            periodCommittedTotal: charges.values.flatMap { $0 }
                .reduce(Decimal.zero) { $0 + $1.transaction.amount },
            currency: period?.currency ?? "USD"
        )
    }

    // MARK: - Pieces

    /// An open budget ends today by definition, which would hide everything
    /// still to come, so it is looked at a calendar month at a time.
    private func window(
        for period: PeriodKey?,
        referenceDate: Date,
        today: Date,
        calendar: Calendar
    ) -> (start: Date, end: Date) {
        if let period, period.periodType != .open {
            return (
                calendar.startOfDay(for: period.startDate),
                calendar.startOfDay(for: period.effectiveEndDate(asOf: referenceDate))
            )
        }
        guard let month = calendar.dateInterval(of: .month, for: today),
              let lastDay = calendar.date(byAdding: .day, value: -1, to: month.end)
        else { return (today, today) }
        return (month.start, lastDay)
    }

    private func categoryNames(of active: [Transaction]) -> [String] {
        var seen = Set<String>()
        return active
            .sorted { $0.createdAt < $1.createdAt }
            .map { $0.categoryName ?? "" }
            .filter { seen.insert($0).inserted }
    }

    private func resolvedDays(calendar: Calendar) async throws -> [String: [Date: RecurrentOccurrenceStatus]] {
        var resolved: [String: [Date: RecurrentOccurrenceStatus]] = [:]
        for occurrence in try await occurrenceRepository.getRecurrentOccurrences() {
            let day = calendar.startOfDay(for: occurrence.occurrenceDate)
            resolved[occurrence.transactionExternalId, default: [:]][day] = occurrence.status
        }
        return resolved
    }

    private func chargesByDay(
        active: [Transaction],
        resolved: [String: [Date: RecurrentOccurrenceStatus]],
        periodStart: Date,
        periodEnd: Date,
        today: Date,
        calendar: Calendar
    ) -> [Date: [SubscriptionCharge]] {
        var charges: [Date: [SubscriptionCharge]] = [:]

        for transaction in active {
            let dates = RecurringExpenseCalculator.chargeDates(
                for: transaction, from: periodStart, through: periodEnd, calendar: calendar
            )
            for date in dates {
                let status: RecurrentChargeStatus
                switch resolved[transaction.clientGeneratedId]?[date] {
                case .PAID: status = .paid
                case .SKIPPED: status = .skipped
                // Nothing recorded: a date already behind us was paid in the
                // ordinary way, without anyone having to confirm it.
                case nil: status = date < today ? .paid : .pending
                }
                charges[date, default: []].append(
                    SubscriptionCharge(transaction: transaction, date: date, status: status)
                )
            }
        }

        return charges
    }

    private func splitUpcoming(
        active: [Transaction],
        resolved: [String: [Date: RecurrentOccurrenceStatus]],
        today: Date,
        calendar: Calendar
    ) -> (dueSoon: [UpcomingCharge], upcoming: [UpcomingCharge]) {
        guard let windowEnd = calendar.date(
            byAdding: .day, value: Self.dueSoonWindowDays, to: today
        ) else { return ([], []) }

        var dueSoon: [UpcomingCharge] = []
        var upcoming: [UpcomingCharge] = []

        for transaction in active {
            guard let next = nextUnresolvedCharge(
                for: transaction, resolved: resolved, today: today, calendar: calendar
            ) else { continue }

            let item = UpcomingCharge(
                transaction: transaction,
                nextChargeDate: next,
                isInCurrentPeriod: next <= windowEnd
            )
            if next <= windowEnd {
                dueSoon.append(item)
            } else {
                upcoming.append(item)
            }
        }

        return (
            dueSoon.sorted { $0.nextChargeDate < $1.nextChargeDate },
            upcoming.sorted { $0.nextChargeDate < $1.nextChargeDate }
        )
    }

    /// The first occurrence from today on that nobody has paid or skipped.
    private func nextUnresolvedCharge(
        for transaction: Transaction,
        resolved: [String: [Date: RecurrentOccurrenceStatus]],
        today: Date,
        calendar: Calendar
    ) -> Date? {
        RecurringExpenseCalculator.nextUnresolvedChargeDate(
            for: transaction,
            resolvedDays: resolved.mapValues { Set($0.keys) },
            today: today,
            calendar: calendar
        )
    }
}
