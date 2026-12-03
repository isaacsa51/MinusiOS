//
//  ResolveRecurrentOccurrenceUseCaseTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct ResolveRecurrentOccurrenceUseCaseTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private struct Fixture {
        let useCase: ResolveRecurrentOccurrenceUseCase
        let transactions: InMemoryTransactionRepository
        let occurrences: InMemoryRecurrentOccurrenceRepository
        let template: Transaction
    }

    private func makeFixture() async throws -> Fixture {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        let occurrences = InMemoryRecurrentOccurrenceRepository()
        let categories = InMemoryCategoryRepository()

        try await periods.save(period: PeriodKey(
            id: UUID(), startDate: date(2026, 6, 1), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 5000, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 31
        ))

        let template = Transaction(
            id: UUID(), amount: 120, createdAt: date(2026, 6, 5),
            clientGeneratedId: "netflix", periodId: UUID(),
            recurrentFrequency: .MONTHLY, subscriptionDay: 5,
            categoryId: UUID(), categoryName: "Netflix",
            isCreditCardCharge: true
        )
        try await transactions.save(transaction: template)

        return Fixture(
            useCase: ResolveRecurrentOccurrenceUseCase(
                transactionRepository: transactions,
                occurrenceRepository: occurrences,
                addExpenseUseCase: AddNewExpenseUseCase(
                    repository: transactions, periodRepo: periods, categoryRepo: categories
                )
            ),
            transactions: transactions,
            occurrences: occurrences,
            template: template
        )
    }

    @Test func payingBooksARealTransactionAndRecordsTheOccurrence() async throws {
        let fixture = try await makeFixture()
        let occurrenceDate = date(2026, 7, 5)

        try await fixture.useCase.markPaid(fixture.template, occurrenceDate: occurrenceDate)

        let recorded = try await fixture.occurrences.getRecurrentOccurrences()
        #expect(recorded.count == 1)
        #expect(recorded.first?.transactionExternalId == "netflix")
        #expect(recorded.first?.status == .PAID)

        // The money has to actually leave the budget, as a one-off: the
        // template keeps the recurrence, and copying it would double-charge.
        let booked = try await fixture.transactions.getAllTransactions()
            .first { $0.id != fixture.template.id }
        #expect(booked?.amount == 120)
        #expect(booked?.categoryName == "Netflix")
        #expect(booked?.isCreditCardCharge == true)
        #expect(booked?.recurrentFrequency == nil)
        #expect(booked?.sourceTransactionId == fixture.template.id)
    }

    @Test func skippingRecordsItWithoutMovingMoney() async throws {
        let fixture = try await makeFixture()

        try await fixture.useCase.skip(fixture.template, occurrenceDate: date(2026, 7, 5))

        let recorded = try await fixture.occurrences.getRecurrentOccurrences()
        #expect(recorded.first?.status == .SKIPPED)
        #expect(try await fixture.transactions.getAllTransactions().count == 1)
    }

    @Test func resolvingACopyRecordsItAgainstTheTemplate() async throws {
        let fixture = try await makeFixture()
        let occurrenceDate = date(2026, 7, 5)

        // What a previous "paid" left behind: a booked copy pointing back at
        // the charge it came from, with an id of its own.
        let copy = Transaction(
            id: UUID(), amount: 120, createdAt: occurrenceDate,
            clientGeneratedId: "booked-copy", periodId: UUID(),
            categoryId: UUID(), categoryName: "Netflix",
            sourceTransactionId: fixture.template.id
        )
        try await fixture.transactions.save(transaction: copy)

        try await fixture.useCase.skip(copy, occurrenceDate: occurrenceDate)

        // Recorded against "netflix", never against the copy — otherwise the
        // charge would keep looking unpaid.
        let recorded = try await fixture.occurrences.getRecurrentOccurrences()
        #expect(recorded.count == 1)
        #expect(recorded.first?.transactionExternalId == "netflix")
    }

    @Test func payingTwiceOnDifferentDatesRecordsBothOccurrences() async throws {
        let fixture = try await makeFixture()

        try await fixture.useCase.markPaid(fixture.template, occurrenceDate: date(2026, 7, 5))
        try await fixture.useCase.markPaid(fixture.template, occurrenceDate: date(2026, 8, 5))

        #expect(try await fixture.occurrences.getRecurrentOccurrences().count == 2)
        // One booked transaction per occurrence, plus the template itself.
        #expect(try await fixture.transactions.getAllTransactions().count == 3)
    }
}
