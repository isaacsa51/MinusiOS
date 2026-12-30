//
//  AnalyticsPlannedCountTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

/// The planned expenses card hides at zero and is the only way into that
/// screen, so zero has to mean there is nothing planned at all.
@MainActor
struct AnalyticsPlannedCountTests {
    private let calendar = Calendar.current

    private func plannedCount(with transactions: [Transaction]) async throws -> Int {
        let periods = InMemoryPeriodRepository()
        let store = InMemoryTransactionRepository()
        try await periods.save(period: PeriodKey(
            id: UUID(), startDate: calendar.startOfDay(for: Date()), endDate: nil,
            mappingNode: .activeBucket, totalBudget: 1000, currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .weekly, daysInPeriod: 7
        ))
        for transaction in transactions {
            try await store.save(transaction: transaction)
        }
        let viewModel = AnalyticsViewModel(
            periodRepo: periods, transactionRepo: store,
            occurrenceRepo: InMemoryRecurrentOccurrenceRepository()
        )
        await viewModel.loadPlanned()
        #expect(viewModel.errorMessage == nil)
        return viewModel.plannedCount
    }

    private func expense(_ frequency: RecurrentFrequency?, daysAgo: Int) -> Transaction {
        Transaction(
            id: UUID(), amount: 100,
            createdAt: calendar.date(byAdding: .day, value: -daysAgo, to: Date())!,
            clientGeneratedId: UUID().uuidString, periodId: UUID(),
            recurrentFrequency: frequency, subscriptionDay: nil,
            categoryId: UUID(), categoryName: "test"
        )
    }

    @Test func isZeroWithoutPlannedExpenses() async throws {
        #expect(try await plannedCount(with: []) == 0)
        #expect(try await plannedCount(with: [expense(nil, daysAgo: 0)]) == 0)
    }

    @Test func countsAnExpenseFallingInThePeriod() async throws {
        #expect(try await plannedCount(with: [expense(.WEEKLY, daysAgo: 7)]) == 1)
    }

    @Test func stillCountsAnExpenseThatFallsAfterThePeriod() async throws {
        // Started ten days ago, so it comes back in about twenty: past the week.
        #expect(try await plannedCount(with: [expense(.MONTHLY, daysAgo: 10)]) == 1)
    }
}
