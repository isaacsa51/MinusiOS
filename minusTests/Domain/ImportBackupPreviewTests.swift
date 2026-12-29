//
//  ImportBackupPreviewTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

/// The preview exists so nothing is applied unseen, so what it counts has to
/// match what the import would actually do.
struct ImportBackupPreviewTests {
    private static let header = "date,amount,category,extra_note,is_recurrent,frequency,end_date,sub_day,id,is_credit,is_credit_paid,period_id,created_at,budget_total,budget_period,budget_start_date,budget_end_date,currency_code,days_in_period,rollover_enabled,rollover_carry_forward,remaining_budget_strategy,current_period_started_at_millis,current_period_id,credit_card_cutoff_day,split_mode,is_adjustment,pocket_id"

    private func makeUseCase() -> ImportBackupUseCase {
        ImportBackupUseCase(
            periodRepository: InMemoryPeriodRepository(),
            transactionRepository: InMemoryTransactionRepository(),
            categoryRepository: InMemoryCategoryRepository(),
            savingsPocketRepository: InMemorySavingsPocketRepository(),
            recurrentOccurrenceRepository: InMemoryRecurrentOccurrenceRepository()
        )
    }

    private static let fullBackup = """
    \(header)
    __META__,,,,,,,,,,,,,11200.00,BIWEEKLY,2026-11-01,2026-11-15,MXN,15,0,0,SPLIT_EQUALLY,1785463401095,1785463401095,3,DYNAMIC,,
    __POCKET__,20000,viaje,,,,2027-03-01,,7,,,,1700000000000,,,,,,,,,,,,,,,
    __ARCHIVED__,900.00,,,,,,,,,,1789492997582,1762000000000,4000.00,BIWEEKLY,2026-10-01,2026-10-15,MXN,,,,,,,,,,
    __PAID_OCCURRENCE__,,,,,,,,287,,,,,,SKIPPED,2026-11-22,,,,,,,,,,,,
    2026-11-05 10:00,120,comida,,,,,,tx-1,0,0,1785463401095,1762340000000,,,,,,,,,,,,,,0,
    2026-11-06 10:00,80,taxi,,,,,,tx-2,0,0,1785463401095,1762350000000,,,,,,,,,,,,,,0,
    2026-11-07 10:00,200,plan cel,,1,MONTHLY,,22,tx-3,0,0,1785463401095,1762360000000,,,,,,,,,,,,,,0,
    2026-10-02 10:00,55,comida,,,,,,tx-4,0,0,1789492997582,1759000000000,,,,,,,,,,,,,,0,
    """

    @Test func countsWhatTheFileHolds() throws {
        let preview = try makeUseCase().preview(csv: Self.fullBackup)

        // Four transactions, of which one is a recurring template and one
        // belongs to a closed period.
        #expect(preview.totalTransactions == 4)
        #expect(preview.recurringPayments == 1)
        #expect(preview.currentPeriodTransactions == 2)
        #expect(preview.completedPeriods == 1)
        #expect(preview.savingsPockets == 1)
        #expect(preview.resolvedOccurrences == 1)
        #expect(preview.discardedRows == 0)
    }

    @Test func describesTheBudgetTheFileCarries() throws {
        let preview = try makeUseCase().preview(csv: Self.fullBackup)

        #expect(preview.budgetTotal == 11200)
        #expect(preview.currencyCode == "MXN")
        #expect(preview.replacesActiveBudget)
        #expect(preview.periodStart != nil)
        #expect(preview.periodEnd != nil)
        #expect(!preview.isBlocked)
    }

    @Test func countsRowsItCannotRead() throws {
        let csv = """
        \(Self.header)
        2026-11-05 10:00,120,comida,,,,,,tx-1,0,0,0,1762340000000,,,,,,,,,,,,,,0,
        not-a-date,120,comida,,,,,,tx-2,0,0,0,1762340000000,,,,,,,,,,,,,,0,
        2026-11-06 10:00,not-a-number,comida,,,,,,tx-3,0,0,0,1762350000000,,,,,,,,,,,,,,0,
        2026-11-07 10:00,0,comida,,,,,,tx-4,0,0,0,1762360000000,,,,,,,,,,,,,,0,
        """

        let preview = try makeUseCase().preview(csv: csv)

        // A bad date, an unreadable amount, and a plain zero that isn't an
        // adjustment or a pocket entry.
        #expect(preview.totalTransactions == 1)
        #expect(preview.discardedRows == 3)
    }

    @Test func aZeroRowSurvivesWhenItBelongsToAPocket() throws {
        let csv = """
        \(Self.header)
        2026-11-06 10:00,0,ahorro,,,,,,pk-1,0,0,0,1762350000000,,,,,,,,,,,,,,1,7
        """

        let preview = try makeUseCase().preview(csv: csv)

        #expect(preview.totalTransactions == 1)
        #expect(preview.discardedRows == 0)
    }

    @Test func refusesAFileThatWouldTradeAWorkingBudgetForABrokenCopy() throws {
        let csv = """
        \(Self.header)
        __META__,,,,,,,,,,,,,11200.00,BIWEEKLY,2026-11-01,2026-11-15,MXN,15,0,0,SPLIT_EQUALLY,1785463401095,1785463401095,3,DYNAMIC,,
        2026-11-05 10:00,120,comida,,,,,,tx-1,0,0,1785463401095,1762340000000,,,,,,,,,,,,,,0,
        not-a-date,120,comida,,,,,,tx-2,0,0,1785463401095,1762340000000,,,,,,,,,,,,,,0,
        """

        #expect(try makeUseCase().preview(csv: csv).isBlocked)
    }

    @Test func aFileWithoutABudgetIsNotBlockedByABadRow() throws {
        let csv = """
        \(Self.header)
        2026-11-05 10:00,120,comida,,,,,,tx-1,0,0,0,1762340000000,,,,,,,,,,,,,,0,
        not-a-date,120,comida,,,,,,tx-2,0,0,0,1762340000000,,,,,,,,,,,,,,0,
        """

        let preview = try makeUseCase().preview(csv: csv)

        // Nothing of the user's is being replaced, so a skipped row is just a
        // skipped row.
        #expect(preview.discardedRows == 1)
        #expect(!preview.replacesActiveBudget)
        #expect(!preview.isBlocked)
    }

    @Test func previewingWritesNothing() async throws {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        let pockets = InMemorySavingsPocketRepository()
        let useCase = ImportBackupUseCase(
            periodRepository: periods,
            transactionRepository: transactions,
            categoryRepository: InMemoryCategoryRepository(),
            savingsPocketRepository: pockets,
            recurrentOccurrenceRepository: InMemoryRecurrentOccurrenceRepository()
        )

        _ = try useCase.preview(csv: Self.fullBackup)

        // The whole point: looking costs nothing.
        #expect(try await periods.getAllPeriods().isEmpty)
        #expect(try await transactions.getAllTransactions().isEmpty)
        #expect(try await pockets.getSavingsPockets().isEmpty)
    }

    @Test func thePreviewMatchesWhatTheImportThenDoes() async throws {
        let transactions = InMemoryTransactionRepository()
        let useCase = ImportBackupUseCase(
            periodRepository: InMemoryPeriodRepository(),
            transactionRepository: transactions,
            categoryRepository: InMemoryCategoryRepository(),
            savingsPocketRepository: InMemorySavingsPocketRepository(),
            recurrentOccurrenceRepository: InMemoryRecurrentOccurrenceRepository()
        )

        let preview = try useCase.preview(csv: Self.fullBackup)
        let result = try await useCase.execute(csv: Self.fullBackup)

        // A preview that promised a different number than the import delivers
        // would be worse than no preview at all.
        #expect(result.importedTransactions == preview.totalTransactions)
        #expect(result.importedSavingsPockets == preview.savingsPockets)
        #expect(result.importedRecurrentOccurrences == preview.resolvedOccurrences)
    }

    @Test func throwsOnAFileThatIsNotABackup() {
        #expect(throws: ImportBackupError.missingHeader) {
            try makeUseCase().preview(csv: "not,a,minus,backup\n1,2,3,4")
        }
        #expect(throws: ImportBackupError.emptyFile) {
            try makeUseCase().preview(csv: "")
        }
    }
}
