//
//  GetSubscriptionsOverviewUseCaseTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct GetSubscriptionsOverviewUseCaseTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func charge(
        id: String,
        _ amount: Decimal,
        _ frequency: RecurrentFrequency,
        from start: Date,
        subscriptionDay: Int? = nil
    ) -> Transaction {
        Transaction(
            id: UUID(), amount: amount, createdAt: start, clientGeneratedId: id,
            periodId: UUID(),
            recurrentFrequency: frequency, subscriptionDay: subscriptionDay,
            categoryId: UUID(), categoryName: id
        )
    }

    /// A period with no stored end date, so the in-memory repository counts it
    /// as active whatever today's real date is. Its effective end comes from
    /// `daysInPeriod`: 1 June plus 30 days is 1 July.
    private func period(start: Date, budget: Decimal = 10000) -> PeriodKey {
        PeriodKey(
            id: UUID(), startDate: start, endDate: nil, mappingNode: .activeBucket,
            totalBudget: budget, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 31
        )
    }

    private func makeUseCase(
        periods: InMemoryPeriodRepository,
        transactions: InMemoryTransactionRepository,
        occurrences: InMemoryRecurrentOccurrenceRepository
    ) -> GetSubscriptionsOverviewUseCase {
        GetSubscriptionsOverviewUseCase(
            transactionRepository: transactions,
            periodRepository: periods,
            occurrenceRepository: occurrences
        )
    }

    @Test func reportsNothingWhenThereAreNoRecurringCharges() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        try await periods.save(period: period(start: date(2026, 6, 1)))
        try await transactions.save(transaction: Transaction(
            id: UUID(), amount: 10, createdAt: date(2026, 6, 2), clientGeneratedId: "one-off",
            periodId: UUID(), categoryId: UUID(), categoryName: "coffee"
        ))

        let overview = try await makeUseCase(
            periods: periods, transactions: transactions,
            occurrences: InMemoryRecurrentOccurrenceRepository()
        ).execute(referenceDate: date(2026, 6, 10))

        #expect(overview.isEmpty)
        #expect(overview.monthlyTotal == 0)
        #expect(overview.chargesByDay.isEmpty)
    }

    @Test func marksPastChargesPaidAndFutureOnesPending() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        try await periods.save(period: period(start: date(2026, 6, 1)))
        try await transactions.save(
            transaction: charge(id: "weekly", 100, .WEEKLY, from: date(2026, 6, 1))
        )

        let overview = try await makeUseCase(
            periods: periods, transactions: transactions,
            occurrences: InMemoryRecurrentOccurrenceRepository()
        ).execute(referenceDate: date(2026, 6, 10))

        // A charge already behind us was paid the ordinary way; nobody has to
        // confirm it after the fact.
        #expect(overview.chargesByDay[date(2026, 6, 1)]?.first?.status == .paid)
        #expect(overview.chargesByDay[date(2026, 6, 8)]?.first?.status == .paid)
        #expect(overview.chargesByDay[date(2026, 6, 15)]?.first?.status == .pending)
    }

    @Test func honoursRecordedPaidAndSkippedOccurrences() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        let occurrences = InMemoryRecurrentOccurrenceRepository()
        try await periods.save(period: period(start: date(2026, 6, 1)))
        try await transactions.save(
            transaction: charge(id: "weekly", 100, .WEEKLY, from: date(2026, 6, 1))
        )
        try await occurrences.resolve(
            transactionExternalId: "weekly", occurrenceDate: date(2026, 6, 15), as: .PAID
        )
        try await occurrences.resolve(
            transactionExternalId: "weekly", occurrenceDate: date(2026, 6, 22), as: .SKIPPED
        )

        let overview = try await makeUseCase(
            periods: periods, transactions: transactions, occurrences: occurrences
        ).execute(referenceDate: date(2026, 6, 10))

        #expect(overview.chargesByDay[date(2026, 6, 15)]?.first?.status == .paid)
        #expect(overview.chargesByDay[date(2026, 6, 22)]?.first?.status == .skipped)
    }

    @Test func splitsTheNextChargeIntoDueSoonOrUpcoming() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        try await periods.save(period: period(start: date(2026, 6, 1)))
        // Next on the 15th — five days out, inside the week-long window.
        try await transactions.save(
            transaction: charge(id: "soon", 100, .WEEKLY, from: date(2026, 6, 1))
        )
        // Next on the 30th, well past it.
        try await transactions.save(
            transaction: charge(id: "later", 50, .MONTHLY, from: date(2026, 5, 30), subscriptionDay: 30)
        )

        let overview = try await makeUseCase(
            periods: periods, transactions: transactions,
            occurrences: InMemoryRecurrentOccurrenceRepository()
        ).execute(referenceDate: date(2026, 6, 10))

        #expect(overview.dueSoon.map(\.transaction.clientGeneratedId) == ["soon"])
        #expect(overview.upcoming.map(\.transaction.clientGeneratedId) == ["later"])
        #expect(overview.daysUntilNextCharge == 5)
    }

    @Test func aResolvedOccurrenceMovesTheNextChargeOn() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        let occurrences = InMemoryRecurrentOccurrenceRepository()
        try await periods.save(period: period(start: date(2026, 6, 1)))
        try await transactions.save(
            transaction: charge(id: "weekly", 100, .WEEKLY, from: date(2026, 6, 1))
        )

        let useCase = makeUseCase(
            periods: periods, transactions: transactions, occurrences: occurrences
        )
        let today = date(2026, 6, 15)

        #expect(try await useCase.execute(referenceDate: today).dueSoon.first?.nextChargeDate == today)

        try await occurrences.resolve(
            transactionExternalId: "weekly", occurrenceDate: today, as: .PAID
        )

        // Dealt with, so the screen looks past it to the following cycle.
        let after = try await useCase.execute(referenceDate: today)
        #expect(after.dueSoon.first?.nextChargeDate == date(2026, 6, 22))
    }

    @Test func totalsTheCommitmentForThePeriodAndPerCycle() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        try await periods.save(period: period(start: date(2026, 6, 1), budget: 4000))
        try await transactions.save(
            transaction: charge(id: "weekly", 100, .WEEKLY, from: date(2026, 6, 1))
        )
        try await transactions.save(
            transaction: charge(id: "monthly", 300, .MONTHLY, from: date(2026, 6, 5), subscriptionDay: 5)
        )

        let overview = try await makeUseCase(
            periods: periods, transactions: transactions,
            occurrences: InMemoryRecurrentOccurrenceRepository()
        ).execute(referenceDate: date(2026, 6, 10))

        #expect(overview.activeCount == 2)
        #expect(overview.monthlyTotal == 733) // 100 × 4.33 + 300
        #expect(overview.monthlyTotalByFrequency[.WEEKLY] == 433)
        #expect(overview.monthlyTotalByFrequency[.MONTHLY] == 300)
        #expect(overview.periodBudgetTotal == 4000)
        #expect(overview.currency == "EUR")
        // Everything falling inside 1 June – 1 July, resolved or not: five
        // weekly charges of 100 and one monthly of 300.
        #expect(overview.periodCommittedTotal == 800)
    }

    @Test func countsEachExpenseOnceHoweverOftenItFalls() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        try await periods.save(period: period(start: date(2026, 6, 1)))
        try await transactions.save(
            transaction: charge(id: "weekly", 100, .WEEKLY, from: date(2026, 6, 1))
        )
        try await transactions.save(
            transaction: charge(id: "monthly", 300, .MONTHLY, from: date(2026, 6, 5), subscriptionDay: 5)
        )

        let overview = try await makeUseCase(
            periods: periods, transactions: transactions,
            occurrences: InMemoryRecurrentOccurrenceRepository()
        ).execute(referenceDate: date(2026, 6, 10))

        #expect(overview.plannedInPeriodCount == 2)
        #expect(overview.categoryNames == ["weekly", "monthly"])
    }

    @Test func anOpenBudgetIsLookedAtAMonthAtATime() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        try await periods.save(period: PeriodKey(
            id: UUID(), startDate: date(2026, 4, 12), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .open, daysInPeriod: 1
        ))
        try await transactions.save(
            transaction: charge(id: "monthly", 300, .MONTHLY, from: date(2026, 5, 20), subscriptionDay: 20)
        )

        let overview = try await makeUseCase(
            periods: periods, transactions: transactions,
            occurrences: InMemoryRecurrentOccurrenceRepository()
        ).execute(referenceDate: date(2026, 6, 10))

        #expect(overview.isOpenPeriod)
        #expect(overview.periodStart == date(2026, 6, 1))
        #expect(overview.periodEnd == date(2026, 6, 30))
        // Still ahead, so ending the window today would have hidden it.
        #expect(overview.chargesByDay[date(2026, 6, 20)]?.first?.status == .pending)
    }
}
