//
//  AddNewExpenseUseCase.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import Foundation

class AddNewExpenseUseCase {
    private let repository: TransactionRepository
    private let periodRepository: PeriodRepository
    private let categoryRepository: CategoryRepository

    // init the "constructor" of the repo, while inyecting on the variable repository itself
    init(
        repository: TransactionRepository,
        periodRepo: PeriodRepository,
        categoryRepo: CategoryRepository
    ) {
        self.repository = repository
        self.periodRepository = periodRepo
        self.categoryRepository = categoryRepo
    }

    /// `categoryName` is whatever the user typed; the category row is resolved
    /// (and created, and its usage recorded) from it here, so no caller has to
    /// invent a category id.
    func execute(
        amount: Decimal,
        categoryName: String?,
        isIncome: Bool = false,
        /// Set for income and decreases — the amount moves the budget instead
        /// of recording a purchase. Travels in the CSV as `is_adjustment`.
        isAdjustment: Bool = false,
        isCreditCardCharge: Bool = false,
        recurrentFrequency: RecurrentFrequency? = nil,
        recurrentEndDate: Date? = nil,
        subscriptionDay: Int? = nil,
        extraNote: String? = nil,
        /// Set when this row is a recurring charge being booked for a given
        /// occurrence, so it points back at the template it came from.
        sourceTransactionId: UUID? = nil
    ) async throws {
        guard amount > 0 else {
            throw TransactionError.invalidAmount
        }
        
        guard let activePeriod = try await periodRepository.getActivePeriod() else {
            throw TransactionError.noActivePeriod
        }

        if recurrentFrequency == .MONTHLY {
            guard let day = subscriptionDay, (1...31).contains(day) else {
                throw TransactionError.invalidSubscriptionDay
            }
        }

        let category = try await categoryRepository.findOrCreate(name: categoryName ?? "")
        // An uncategorized transaction has no category row to point at, so it
        // gets a placeholder. Only a categorized row's id is meaningful.
        let categoryId = category?.id ?? UUID()

        let transaction = Transaction(
            id: UUID(),
            amount: amount,
            createdAt: Date(),
            clientGeneratedId: UUID().uuidString,
            periodId: activePeriod.id,
            isDeleted: false,
            recurrentFrequency: recurrentFrequency,
            recurrentEndDate: recurrentEndDate,
            subscriptionDay: subscriptionDay,
            categoryId: categoryId,
            // The resolved row's name, so the transaction and the category
            // agree on spelling and whitespace.
            categoryName: category?.name ?? categoryName,
            isIncome: isIncome,
            isCreditCardCharge: isCreditCardCharge,
            extraNote: Self.normalized(extraNote),
            isAdjustment: isAdjustment,
            sourceTransactionId: sourceTransactionId
        )
        
        try await repository.save(transaction: transaction)

        if let frequency = recurrentFrequency {
            RecurringNotificationService.schedule(
                transactionId: transaction.id,
                amount: amount,
                categoryName: categoryName,
                frequency: frequency,
                startDate: transaction.createdAt,
                endDate: recurrentEndDate,
                subscriptionDay: subscriptionDay
            )
        }
    }

    /// A blank note is no note — keeps whitespace out of the store.
    private static func normalized(_ note: String?) -> String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
