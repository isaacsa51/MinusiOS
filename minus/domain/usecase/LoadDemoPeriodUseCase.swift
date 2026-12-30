//
//  LoadDemoPeriodUseCase.swift
//  minus
//

import Foundation

/// Swaps the running budget for `DemoData`. The budget it replaces goes for
/// good, with everything recorded in it; the user's finished periods stay.
class LoadDemoPeriodUseCase {
    private let periodRepository: PeriodRepository
    private let transactionRepository: TransactionRepository
    private let categoryRepository: CategoryRepository
    private let occurrenceRepository: RecurrentOccurrenceRepository

    init(
        periodRepository: PeriodRepository,
        transactionRepository: TransactionRepository,
        categoryRepository: CategoryRepository,
        occurrenceRepository: RecurrentOccurrenceRepository
    ) {
        self.periodRepository = periodRepository
        self.transactionRepository = transactionRepository
        self.categoryRepository = categoryRepository
        self.occurrenceRepository = occurrenceRepository
    }

    func execute(now: Date = Date()) async throws {
        let existing = try await periodRepository.getAllPeriods()
        let active = try await periodRepository.getActivePeriod()
        // An earlier demo goes too, history and all, or they would pile up.
        let replaced = existing.filter { $0.id == active?.id || DemoData.isDemo($0) }

        let demo = DemoData(
            currency: active?.currency ?? existing.first?.currency ?? "MXN",
            categoryIds: try await categoryIds(now: now),
            referenceDate: now
        )

        // The demo is written in full before anything is removed: if it fails,
        // it is what gets taken back out, and the user's budget is untouched.
        do {
            for period in demo.pastPeriods {
                try await periodRepository.save(period: period)
            }
            for transaction in demo.transactions {
                try await transactionRepository.save(transaction: transaction)
            }
            try await occurrenceRepository.save(recurrentOccurrences: demo.occurrences)
            // Last, because saving a period is what refreshes the widgets.
            try await periodRepository.save(period: demo.currentPeriod)
        } catch {
            for period in demo.pastPeriods + [demo.currentPeriod] {
                try? await remove(period)
            }
            throw error
        }

        for period in replaced {
            try await remove(period)
        }

        // Anything else still open would compete to be the active one.
        for period in existing where !replaced.contains(where: { $0.id == period.id }) {
            guard period.endDate == nil || period.endDate! > now else { continue }
            try await periodRepository.closePeriod(id: period.id, finalEndDate: now)
            PeriodEndNotificationService.cancel(periodId: period.id)
        }

        if let endDate = demo.currentPeriod.endDate {
            PeriodEndNotificationService.schedule(periodId: demo.currentPeriod.id, endDate: endDate)
        }
    }

    private func remove(_ period: PeriodKey) async throws {
        let deleteTransaction = DeleteTransactionUseCase(repository: transactionRepository)
        for transaction in try await transactionRepository.getTransactions(forPeriod: period.id) {
            try await deleteTransaction.execute(transactionId: transaction.id)
        }
        try await periodRepository.deletePeriod(id: period.id)
        PeriodEndNotificationService.cancel(periodId: period.id)
    }

    /// Reuses the user's own categories as they are. `findOrCreate` would count
    /// the demo as real use and reorder their suggestions.
    private func categoryIds(now: Date) async throws -> [DemoData.CategoryKind: UUID] {
        var ids: [DemoData.CategoryKind: UUID] = [:]
        for kind in DemoData.CategoryKind.allCases {
            if let existing = try await categoryRepository.getCategory(named: kind.name) {
                ids[kind] = existing.id
            } else {
                let created = Category(id: UUID(), name: kind.name, usageCount: 1, lastUsedAt: now, createdAt: now)
                try await categoryRepository.save(category: created)
                ids[kind] = created.id
            }
        }
        return ids
    }
}
