//
//  AddNewExpenseUseCaseTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct AddNewExpenseUseCaseTests {
    @Test func rejectsNonPositiveAmount() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        try await periodRepo.save(period: PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        ))
        let useCase = AddNewExpenseUseCase(repository: txRepo, periodRepo: periodRepo, categoryRepo: InMemoryCategoryRepository())

        await #expect(throws: TransactionError.invalidAmount) {
            try await useCase.execute(amount: 0, categoryName: "Test")
        }
    }

    @Test func rejectsWhenNoActivePeriod() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        let useCase = AddNewExpenseUseCase(repository: txRepo, periodRepo: periodRepo, categoryRepo: InMemoryCategoryRepository())

        await #expect(throws: TransactionError.noActivePeriod) {
            try await useCase.execute(amount: 10, categoryName: "Test")
        }
    }

    @Test func rejectsMonthlyRecurrenceWithoutValidSubscriptionDay() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        try await periodRepo.save(period: PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        ))
        let useCase = AddNewExpenseUseCase(repository: txRepo, periodRepo: periodRepo, categoryRepo: InMemoryCategoryRepository())

        await #expect(throws: TransactionError.invalidSubscriptionDay) {
            try await useCase.execute(
                amount: 10, categoryName: "Netflix",
                recurrentFrequency: .MONTHLY, subscriptionDay: nil
            )
        }
    }

    @Test func acceptsMonthlyRecurrenceWithValidSubscriptionDay() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        try await periodRepo.save(period: PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        ))
        let useCase = AddNewExpenseUseCase(repository: txRepo, periodRepo: periodRepo, categoryRepo: InMemoryCategoryRepository())

        try await useCase.execute(
            amount: 15, categoryName: "Netflix",
            recurrentFrequency: .MONTHLY, subscriptionDay: 15
        )

        let saved = try await txRepo.getAllTransactions()
        #expect(saved.first?.subscriptionDay == 15)
        #expect(saved.first?.isRecurrent == true)
    }

    @Test func savesTransactionAgainstActivePeriod() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        let period = PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        )
        try await periodRepo.save(period: period)
        let useCase = AddNewExpenseUseCase(repository: txRepo, periodRepo: periodRepo, categoryRepo: InMemoryCategoryRepository())

        try await useCase.execute(amount: 42, categoryName: "Coffee", isCreditCardCharge: true)

        let saved = try await txRepo.getAllTransactions()
        #expect(saved.count == 1)
        #expect(saved.first?.amount == 42)
        #expect(saved.first?.periodId == period.id)
        #expect(saved.first?.isCreditCardCharge == true)
        #expect(saved.first?.isIncome == false)
    }

    // MARK: - Categories

    @Test func savingRecordsTheCategoryAndPointsTheTransactionAtIt() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        let categoryRepo = InMemoryCategoryRepository()
        try await periodRepo.save(period: PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        ))
        let useCase = AddNewExpenseUseCase(
            repository: txRepo, periodRepo: periodRepo, categoryRepo: categoryRepo
        )

        // Typed twice, with stray whitespace the second time.
        try await useCase.execute(amount: 40, categoryName: "comida")
        try await useCase.execute(amount: 25, categoryName: "  comida  ")

        let categories = try await categoryRepo.getActiveCategories()
        #expect(categories.count == 1)
        #expect(categories.first?.name == "comida")
        #expect(categories.first?.usageCount == 2)
        #expect(categories.first?.lastUsedAt != nil)

        // The transaction points at the real row now, not at a throwaway id.
        let transactions = try await txRepo.getAllTransactions()
        #expect(Set(transactions.map(\.categoryId)) == [categories.first!.id])
        #expect(transactions.allSatisfy { $0.categoryName == "comida" })
    }

    @Test func anUncategorizedTransactionCreatesNoCategory() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        let categoryRepo = InMemoryCategoryRepository()
        try await periodRepo.save(period: PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        ))
        let useCase = AddNewExpenseUseCase(
            repository: txRepo, periodRepo: periodRepo, categoryRepo: categoryRepo
        )

        try await useCase.execute(amount: 40, categoryName: nil)
        try await useCase.execute(amount: 40, categoryName: "   ")

        #expect(try await categoryRepo.getAllCategories().isEmpty)
    }
}
