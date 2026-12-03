//
//  GetCategoryLimitsUseCase.swift
//  minus
//

import Foundation

/// Pulls together what each limited category has spent in the window its limit
/// covers.
class GetCategoryLimitsUseCase {
    private let categoryRepository: CategoryRepository
    private let transactionRepository: TransactionRepository
    private let periodRepository: PeriodRepository

    init(
        categoryRepository: CategoryRepository,
        transactionRepository: TransactionRepository,
        periodRepository: PeriodRepository
    ) {
        self.categoryRepository = categoryRepository
        self.transactionRepository = transactionRepository
        self.periodRepository = periodRepository
    }

    func execute(
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> [CategoryLimitStatus] {
        let categories = try await categoryRepository.getAllCategories()
        guard categories.contains(where: { $0.limit != nil }) else { return [] }

        let period = try await periodRepository.getActivePeriod()
        // A weekly limit doesn't need a period at all, so a missing one falls
        // back to today rather than dropping every limit.
        let periodStart = period?.startDate ?? referenceDate
        let periodEnd = period?.effectiveEndDate(asOf: referenceDate) ?? referenceDate

        return CategoryLimitCalculator.statuses(
            of: categories,
            // Limits are measured across whatever window they cover, which for
            // a weekly one can straddle two budget periods.
            in: try await transactionRepository.getAllTransactions(),
            periodStart: periodStart,
            periodEnd: periodEnd,
            today: referenceDate,
            calendar: calendar
        )
    }

    /// The limit for one category, for the live indicator in the editor.
    func execute(
        forCategoryNamed name: String,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> CategoryLimitStatus? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try await execute(referenceDate: referenceDate, calendar: calendar)
            .first { $0.name == trimmed }
    }
}

/// Setting or clearing what a category may take out of a window.
class SetCategoryLimitUseCase {
    private let categoryRepository: CategoryRepository

    init(categoryRepository: CategoryRepository) {
        self.categoryRepository = categoryRepository
    }

    /// A nil `limit` clears it.
    func execute(categoryNamed name: String, limit: CategoryLimit?) async throws {
        guard var category = try await categoryRepository.getCategory(named: name) else { return }
        category.limit = limit
        try await categoryRepository.save(category: category)
    }
}
