//
//  ImportActivePeriodTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

/// Which budget is live after an import.
///
/// `getActivePeriod` picks the latest start date that hasn't ended, so a
/// budget created today outranks one a backup says began weeks ago — the
/// import has to hand over explicitly rather than hope the ordering works out.
struct ImportActivePeriodTests {
    private static let header = "date,amount,category,extra_note,is_recurrent,frequency,end_date,sub_day,id,is_credit,is_credit_paid,period_id,created_at,budget_total,budget_period,budget_start_date,budget_end_date,currency_code,days_in_period,rollover_enabled,rollover_carry_forward,remaining_budget_strategy,current_period_started_at_millis,current_period_id,credit_card_cutoff_day,split_mode,is_adjustment,pocket_id"

    /// A backup whose budget is still running, well clear of today either way.
    private static let runningBackup = """
    \(header)
    __META__,,,,,,,,,,,,,9000.00,BIWEEKLY,2030-01-01,2030-01-15,EUR,15,0,0,SPLIT_EQUALLY,1785463401095,file-period,,DYNAMIC,,
    2030-01-05 10:00,120,comida,,,,,,tx-1,0,0,file-period,1762340000000,,,,,,,,,,,,,,0,
    """

    /// One whose budget ended years ago.
    private static let staleBackup = """
    \(header)
    __META__,,,,,,,,,,,,,9000.00,BIWEEKLY,2020-01-01,2020-01-15,EUR,15,0,0,SPLIT_EQUALLY,1785463401095,old-period,,DYNAMIC,,
    2020-01-05 10:00,120,comida,,,,,,tx-old,0,0,old-period,1762340000000,,,,,,,,,,,,,,0,
    """

    /// One carrying transactions but no budget of its own.
    private static let budgetlessBackup = """
    \(header)
    2026-11-05 10:00,120,comida,,,,,,tx-2,0,0,0,1762340000000,,,,,,,,,,,,,,0,
    """

    private func runningLocalPeriod() -> PeriodKey {
        PeriodKey(
            id: UUID(),
            startDate: Calendar.current.date(byAdding: .day, value: -2, to: Date())!,
            endDate: Calendar.current.date(byAdding: .day, value: 20, to: Date())!,
            mappingNode: .activeBucket, totalBudget: 5000, currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .monthly, daysInPeriod: 30,
            externalId: "mine"
        )
    }

    private func makeUseCase(
        periods: InMemoryPeriodRepository,
        transactions: InMemoryTransactionRepository = InMemoryTransactionRepository()
    ) -> ImportBackupUseCase {
        ImportBackupUseCase(
            periodRepository: periods,
            transactionRepository: transactions,
            categoryRepository: InMemoryCategoryRepository(),
            savingsPocketRepository: InMemorySavingsPocketRepository(),
            recurrentOccurrenceRepository: InMemoryRecurrentOccurrenceRepository()
        )
    }

    @Test func theBackupsBudgetTakesOverFromTheRunningOne() async throws {
        let periods = InMemoryPeriodRepository()
        let mine = runningLocalPeriod()
        try await periods.save(period: mine)

        let result = try await makeUseCase(periods: periods).execute(csv: Self.runningBackup)

        #expect(result.activePeriod == .replacedFromFile)

        let active = try await periods.getActivePeriod()
        #expect(active?.externalId == "file-period")
        #expect(active?.totalBudget == 9000)
        #expect(active?.currency == "EUR")
    }

    @Test func theOldBudgetIsClosedRatherThanDeleted() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        let mine = runningLocalPeriod()
        try await periods.save(period: mine)
        try await transactions.save(transaction: Transaction(
            id: UUID(), amount: 75, createdAt: Date(), clientGeneratedId: "kept",
            periodId: mine.id, categoryId: UUID(), categoryName: "comida"
        ))

        _ = try await makeUseCase(periods: periods, transactions: transactions)
            .execute(csv: Self.runningBackup)

        // It becomes a past period: still there, with its transactions, just
        // no longer the one being spent from.
        let closed = try await periods.getPeriod(id: mine.id)
        #expect(closed != nil)
        #expect(closed?.endDate != nil)
        #expect(closed!.endDate! <= Date())
        #expect(try await transactions.getTransaction(byClientGeneratedId: "kept") != nil)
    }

    @Test func aClosedBudgetNeverEndsBeforeItBegan() async throws {
        let periods = InMemoryPeriodRepository()
        let mine = runningLocalPeriod()
        try await periods.save(period: mine)

        // The backup's budget starts in 2030, so "the day before it" is years
        // after this period began — the clamp has to keep the end sane.
        _ = try await makeUseCase(periods: periods).execute(csv: Self.runningBackup)

        let closed = try await periods.getPeriod(id: mine.id)
        #expect(closed!.endDate! >= closed!.startDate)
    }

    @Test func aBackupWithoutABudgetLeavesTheRunningOneAlone() async throws {
        let periods = InMemoryPeriodRepository()
        let mine = runningLocalPeriod()
        try await periods.save(period: mine)

        let result = try await makeUseCase(periods: periods).execute(csv: Self.budgetlessBackup)

        #expect(result.activePeriod == .keptExisting)
        #expect(try await periods.getActivePeriod()?.id == mine.id)
        #expect(try await periods.getPeriod(id: mine.id)?.endDate == mine.endDate)
    }

    @Test func noBudgetOnEitherSideAsksForOne() async throws {
        let periods = InMemoryPeriodRepository()

        let result = try await makeUseCase(periods: periods).execute(csv: Self.budgetlessBackup)

        #expect(result.activePeriod == .needsSetup)
    }

    @Test func aBackupWhoseBudgetAlreadyEndedAsksForANewOne() async throws {
        let periods = InMemoryPeriodRepository()
        try await periods.save(period: runningLocalPeriod())

        let result = try await makeUseCase(periods: periods).execute(csv: Self.staleBackup)

        // The file's budget ended in 2020 and the user's was closed to make
        // way for it, so nothing is running and they have to be told.
        #expect(result.activePeriod == .needsSetup)
        #expect(try await periods.getActivePeriod() == nil)
    }

    @Test func importingTheSameBackupTwiceIsStable() async throws {
        let periods = InMemoryPeriodRepository()
        try await periods.save(period: runningLocalPeriod())
        let useCase = makeUseCase(periods: periods)

        _ = try await useCase.execute(csv: Self.runningBackup)
        let second = try await useCase.execute(csv: Self.runningBackup)

        // The second pass finds its own period already there and must not
        // close it on the way to adopting it.
        #expect(second.activePeriod == .replacedFromFile)
        #expect(try await periods.getActivePeriod()?.externalId == "file-period")
    }
}
