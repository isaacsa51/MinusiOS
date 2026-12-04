//
//  HistoryMarkAsPaidTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

/// Settling a recurring charge from the history.
///
/// The point of the button is paying early: the expense is booked today, but
/// the occurrence it settles is the one still coming — so the charge must not
/// come round again when its due date arrives.
@MainActor
struct HistoryMarkAsPaidTests {
    private let calendar = Calendar.current

    private struct Fixture {
        let viewModel: HistoryViewModel
        let transactions: InMemoryTransactionRepository
        let occurrences: InMemoryRecurrentOccurrenceRepository
        let charge: Transaction
    }

    /// A monthly charge whose next occurrence falls two days from now.
    private func makeFixture(daysUntilDue: Int = 2) async throws -> Fixture {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        let occurrences = InMemoryRecurrentOccurrenceRepository()

        try await periods.save(period: PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 5000, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        ))

        let dueDay = calendar.date(byAdding: .day, value: daysUntilDue, to: Date())!
        let charge = Transaction(
            id: UUID(),
            amount: 200,
            // Anchored a month back so the next occurrence lands on the due day.
            createdAt: calendar.date(byAdding: .month, value: -1, to: dueDay)!,
            clientGeneratedId: "netflix",
            periodId: UUID(),
            recurrentFrequency: .MONTHLY,
            subscriptionDay: calendar.component(.day, from: dueDay),
            categoryId: UUID(), categoryName: "Netflix",
            isCreditCardCharge: true
        )
        try await transactions.save(transaction: charge)

        let viewModel = HistoryViewModel(
            transactionRepository: transactions,
            periodRepository: periods,
            categoryRepository: InMemoryCategoryRepository(),
            occurrenceRepository: occurrences
        )
        await viewModel.load()

        return Fixture(
            viewModel: viewModel, transactions: transactions,
            occurrences: occurrences, charge: charge
        )
    }

    @Test func offersTheNextOutstandingCharge() async throws {
        let fixture = try await makeFixture()

        let due = fixture.viewModel.nextChargeDates[fixture.charge.id]
        #expect(due != nil)
        #expect(calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: Date()), to: due!
        ).day == 2)
    }

    @Test func booksTodaysExpenseForAChargeDueInTwoDays() async throws {
        let fixture = try await makeFixture()

        await fixture.viewModel.markAsPaid(fixture.charge)

        let booked = try await fixture.transactions.getAllTransactions()
            .first { $0.id != fixture.charge.id }
        #expect(booked?.amount == 200)
        #expect(booked?.categoryName == "Netflix")
        #expect(booked?.isCreditCardCharge == true)
        // Dated now, not on the due date.
        #expect(calendar.isDateInToday(booked!.createdAt))
        // A one-off: copying the recurrence would charge every cycle twice.
        #expect(booked?.recurrentFrequency == nil)
        #expect(booked?.sourceTransactionId == fixture.charge.id)
    }

    @Test func thePaidChargeDoesNotComeRoundAgainOnItsDueDate() async throws {
        let fixture = try await makeFixture()
        let originalDue = fixture.viewModel.nextChargeDates[fixture.charge.id]!

        await fixture.viewModel.markAsPaid(fixture.charge)

        // The occurrence that was two days out is settled...
        let recorded = try await fixture.occurrences.getRecurrentOccurrences()
        #expect(recorded.count == 1)
        #expect(recorded.first?.transactionExternalId == "netflix")
        #expect(recorded.first?.occurrenceDate == calendar.startOfDay(for: originalDue))

        // ...so what's outstanding now is the following cycle, not that one.
        let nextDue = fixture.viewModel.nextChargeDates[fixture.charge.id]
        #expect(nextDue != nil)
        #expect(nextDue! > originalDue)
    }

    @Test func payingTwiceSettlesTwoDifferentCycles() async throws {
        let fixture = try await makeFixture()

        await fixture.viewModel.markAsPaid(fixture.charge)
        await fixture.viewModel.markAsPaid(fixture.charge)

        // Two occurrences, two booked expenses, plus the charge itself.
        #expect(try await fixture.occurrences.getRecurrentOccurrences().count == 2)
        #expect(try await fixture.transactions.getAllTransactions().count == 3)
    }

    @Test func aPlainExpenseHasNothingToSettle() async throws {
        let fixture = try await makeFixture()
        let oneOff = Transaction(
            id: UUID(), amount: 40, createdAt: Date(), clientGeneratedId: "coffee",
            periodId: UUID(), categoryId: UUID(), categoryName: "cafe"
        )
        try await fixture.transactions.save(transaction: oneOff)
        await fixture.viewModel.load()

        #expect(fixture.viewModel.nextChargeDates[oneOff.id] == nil)
    }
}
