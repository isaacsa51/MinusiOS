//
//  BackfillCategoriesUseCase.swift
//  minus
//

import Foundation

/// Builds the category table out of the names already recorded on existing
/// transactions, for stores written before categories were rows of their own.
///
/// Runs only when the table is empty, so calling it on every launch is safe and
/// it never fights the user's own edits. Without it, upgrading would empty the
/// editor's suggestion list until every category had been typed again.
///
/// It does **not** repoint existing transactions' `categoryId` at the rows it
/// creates. Those ids were never meaningful — the editor generated a fresh one
/// per save — and nothing reads them: analytics, limits and suggestions all
/// match on the category *name*. Rows written from here on do carry the real
/// id.
class BackfillCategoriesUseCase {
    private let categoryRepository: CategoryRepository
    private let transactionRepository: TransactionRepository

    init(categoryRepository: CategoryRepository, transactionRepository: TransactionRepository) {
        self.categoryRepository = categoryRepository
        self.transactionRepository = transactionRepository
    }

    /// How many categories were created. Zero means there was nothing to do.
    @discardableResult
    func execute() async throws -> Int {
        guard try await categoryRepository.getAllCategories().isEmpty else { return 0 }

        let transactions = try await transactionRepository.getAllTransactions()

        // Usage count and first/last use are derived from the transactions, so a
        // backfilled list sorts the same way a grown one would.
        var tally: [String: (count: Int, lastUsedAt: Date, createdAt: Date)] = [:]
        for transaction in transactions {
            let name = transaction.categoryName?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { continue }

            if let running = tally[name] {
                tally[name] = (
                    running.count + 1,
                    max(running.lastUsedAt, transaction.createdAt),
                    min(running.createdAt, transaction.createdAt)
                )
            } else {
                tally[name] = (1, transaction.createdAt, transaction.createdAt)
            }
        }

        for (name, totals) in tally {
            try await categoryRepository.save(
                category: Category(
                    id: UUID(),
                    name: name,
                    usageCount: totals.count,
                    lastUsedAt: totals.lastUsedAt,
                    createdAt: totals.createdAt
                )
            )
        }

        return tally.count
    }
}
