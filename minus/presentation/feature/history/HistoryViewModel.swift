//
//  HistoryViewModel.swift
//  minus
//

import Foundation

@MainActor
@Observable
class HistoryViewModel {
    private(set) var transactions: [Transaction] = []
    /// The next charge each recurring payment still owes, by transaction id.
    /// Nil for one-offs and for charges with nothing left to settle.
    private(set) var nextChargeDates: [UUID: Date] = [:]
    var errorMessage: String?

    /// What's in the search box.
    var searchText = ""
    /// What the filter sheet has narrowed to. Kept apart from the text so
    /// clearing one doesn't silently clear the other.
    var sheetFilter = HistoryFilter()

    /// Both halves combined, which is what the list consults.
    var activeFilter: HistoryFilter {
        var combined = HistorySearchParser.parse(searchText)
        combined.dateRange = sheetFilter.dateRange
        combined.kinds = sheetFilter.kinds
        combined.categories = sheetFilter.categories
        return combined
    }

    var isFiltering: Bool { !activeFilter.isEmpty }

    /// The rows that survive the filter, newest first.
    var matchingTransactions: [Transaction] {
        let filter = activeFilter
        guard !filter.isEmpty else { return transactions }
        return transactions.filter { filter.matches($0) }
    }

    /// Every category that appears in the history, for the sheet to offer.
    var availableCategories: [String] {
        Array(Set(transactions.compactMap(\.categoryName).filter { !$0.isEmpty })).sorted()
    }

    func clearFilters() {
        searchText = ""
        sheetFilter = HistoryFilter()
    }

    private let transactionRepository: TransactionRepository
    private let occurrenceRepository: RecurrentOccurrenceRepository
    private let deleteTransactionUseCase: DeleteTransactionUseCase
    private let resolveOccurrenceUseCase: ResolveRecurrentOccurrenceUseCase

    init(
        transactionRepository: TransactionRepository,
        periodRepository: PeriodRepository,
        categoryRepository: CategoryRepository,
        occurrenceRepository: RecurrentOccurrenceRepository
    ) {
        self.transactionRepository = transactionRepository
        self.occurrenceRepository = occurrenceRepository
        self.deleteTransactionUseCase = DeleteTransactionUseCase(repository: transactionRepository)
        self.resolveOccurrenceUseCase = ResolveRecurrentOccurrenceUseCase(
            transactionRepository: transactionRepository,
            occurrenceRepository: occurrenceRepository,
            addExpenseUseCase: AddNewExpenseUseCase(
                repository: transactionRepository,
                periodRepo: periodRepository,
                categoryRepo: categoryRepository
            )
        )
    }

    func load() async {
        do {
            transactions = try await transactionRepository.getAllTransactions()
            let resolved = RecurringExpenseCalculator.resolvedDays(
                from: try await occurrenceRepository.getRecurrentOccurrences()
            )

            nextChargeDates = Dictionary(
                uniqueKeysWithValues: transactions
                    .filter { $0.recurrentFrequency != nil && !$0.isDeleted }
                    .compactMap { transaction in
                        RecurringExpenseCalculator.nextUnresolvedChargeDate(
                            for: transaction, resolvedDays: resolved
                        ).map { (transaction.id, $0) }
                    }
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteTransaction(id: UUID) async {
        do {
            try await deleteTransactionUseCase.execute(transactionId: id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Settles the charge's next outstanding occurrence and books today's
    /// expense for it.
    ///
    /// The occurrence recorded is the one coming up — which may still be days
    /// away — while the expense is dated now. Paying early is still paying:
    /// the charge mustn't come round again when its due date arrives.
    func markAsPaid(_ transaction: Transaction) async {
        guard let occurrenceDate = nextChargeDates[transaction.id] else { return }
        do {
            try await resolveOccurrenceUseCase.markPaid(
                transaction, occurrenceDate: occurrenceDate
            )
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
