//
//  LoadDemoPeriodUseCaseTests.swift
//  minusTests
//

import Testing
import Foundation
import SwiftData
@testable import minus

@MainActor
struct LoadDemoPeriodUseCaseTests {
    private let calendar = Calendar.current
    // The real store: what matters here is what is left in it.
    private let container = ModelContainerProvider.makeInMemoryContainer()
    private let periods: PeriodReportRepositoryImpl
    private let transactions: TransactionRepositoryImpl
    private let categories: CategoryRepositoryImpl
    private let occurrences: RecurrentOccurrenceRepositoryImpl
    private let pockets: SavingsPocketRepositoryImpl

    init() {
        let context = container.mainContext
        periods = PeriodReportRepositoryImpl(context: context)
        transactions = TransactionRepositoryImpl(context: context)
        categories = CategoryRepositoryImpl(context: context)
        occurrences = RecurrentOccurrenceRepositoryImpl(context: context)
        pockets = SavingsPocketRepositoryImpl(context: context)
    }

    private var loadDemo: LoadDemoPeriodUseCase {
        LoadDemoPeriodUseCase(
            periodRepository: periods, transactionRepository: transactions,
            categoryRepository: categories, occurrenceRepository: occurrences
        )
    }

    /// A finished period and a running one, each with an expense.
    private func seedUserData() async throws -> (past: PeriodKey, active: PeriodKey) {
        func period(startingDaysAgo days: Int, end: Date?) -> PeriodKey {
            PeriodKey(
                id: UUID(), startDate: calendar.date(byAdding: .day, value: -days, to: Date())!,
                endDate: end, mappingNode: .activeBucket, totalBudget: 500, currency: "EUR",
                remainingStrategy: .SPLIT_EQUALLY, periodType: .open, daysInPeriod: 1
            )
        }
        let past = period(
            startingDaysAgo: 200, end: calendar.date(byAdding: .day, value: -150, to: Date())!
        )
        let active = period(startingDaysAgo: 0, end: nil)
        for period in [past, active] {
            try await periods.save(period: period)
            try await transactions.save(transaction: Transaction(
                id: UUID(), amount: 42, createdAt: period.startDate,
                clientGeneratedId: UUID().uuidString, periodId: period.id,
                categoryId: UUID(), categoryName: "mine"
            ))
        }
        return (past, active)
    }

    @Test func theDemoIsAnEighteenDayPeriodOnItsThirdDay() async throws {
        try await loadDemo.execute()

        let active = try #require(try await periods.getActivePeriod())
        let end = try #require(active.endDate)
        let today = calendar.startOfDay(for: Date())
        #expect(calendar.dateComponents([.day], from: active.startDate, to: today).day == 2)
        #expect(calendar.dateComponents([.day], from: active.startDate, to: end).day == 17)
        #expect(active.daysInPeriod == 18)
    }

    @Test func itReplacesTheRunningPeriodAndKeepsFinishedOnes() async throws {
        let user = try await seedUserData()

        try await loadDemo.execute()

        #expect(try await periods.getPeriod(id: user.active.id) == nil)
        #expect(try await transactions.getTransactions(forPeriod: user.active.id).isEmpty)
        #expect(try await periods.getPeriod(id: user.past.id) != nil)
        #expect(try await transactions.getTransactions(forPeriod: user.past.id).count == 1)
        #expect(try await periods.getActivePeriod()?.currency == "EUR")
    }

    @Test func loadingItAgainDoesNotPileUp() async throws {
        try await loadDemo.execute()
        let count = try await transactions.getAllTransactions().count

        try await loadDemo.execute()

        #expect(try await periods.getAllPeriods().count == 4)
        #expect(try await transactions.getAllTransactions().count == count)
        #expect(try await categories.getAllCategories().count == DemoData.CategoryKind.allCases.count)
    }

    @Test func aBackupMadeBeforeBringsThePeriodBack() async throws {
        let user = try await seedUserData()
        let csv = try await ExportBackupUseCase(
            periodRepository: periods, transactionRepository: transactions,
            savingsPocketRepository: pockets, recurrentOccurrenceRepository: occurrences
        ).execute()

        try await loadDemo.execute()
        _ = try await ImportBackupUseCase(
            periodRepository: periods, transactionRepository: transactions,
            categoryRepository: categories, savingsPocketRepository: pockets,
            recurrentOccurrenceRepository: occurrences
        ).execute(csv: csv)

        let active = try #require(try await periods.getActivePeriod())
        #expect(active.totalBudget == user.active.totalBudget)
        #expect(try await transactions.getTransactions(forPeriod: active.id).map(\.amount) == [42])
    }

    /// Whatever the day it is loaded on — month ends and leap days included —
    /// the demo holds together.
    @Test func itHoldsTogetherOnEveryDayOfTheYear() throws {
        for offset in 0..<366 {
            let now = try #require(calendar.date(
                from: DateComponents(year: 2028, month: 1, day: 1 + offset, hour: 7)
            ))
            let demo = DemoData(currency: "MXN", categoryIds: [:], referenceDate: now)
            let all = Dictionary(
                uniqueKeysWithValues: ([demo.currentPeriod] + demo.pastPeriods).map { ($0.id, $0) }
            )

            #expect(demo.occurrences.count == 3)
            for transaction in demo.transactions {
                let period = try #require(all[transaction.periodId])
                #expect(transaction.createdAt <= now)
                #expect(transaction.createdAt >= period.startDate)
                #expect(transaction.createdAt <= period.effectiveEndDate)
            }

            // The three monthly charges are still ahead inside this period.
            let end = try #require(demo.currentPeriod.endDate)
            let ahead = demo.transactions.filter { transaction in
                transaction.periodId != demo.currentPeriod.id && !RecurringExpenseCalculator
                    .chargeDates(for: transaction, from: now, through: end).isEmpty
            }
            #expect(ahead.count == 3)
        }
    }

    @Test func oneFinishedPeriodWentOverBudget() {
        let demo = DemoData(currency: "MXN", categoryIds: [:])
        let overspent = demo.pastPeriods.filter { period in
            let spent = demo.transactions.filter { $0.periodId == period.id }
                .reduce(Decimal.zero) { $1.isIncome ? $0 - $1.amount : $0 + $1.amount }
            return spent > period.totalBudget
        }
        #expect(overspent.count == 1)
    }
}
