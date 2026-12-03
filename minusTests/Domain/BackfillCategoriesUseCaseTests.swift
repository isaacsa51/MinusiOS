//
//  BackfillCategoriesUseCaseTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct BackfillCategoriesUseCaseTests {
    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: dayOfMonth))!
    }

    private func transaction(_ categoryName: String?, on date: Date) -> Transaction {
        Transaction(
            id: UUID(), amount: 10, createdAt: date, clientGeneratedId: UUID().uuidString,
            periodId: UUID(), categoryId: UUID(), categoryName: categoryName
        )
    }

    @Test func buildsTheTableFromExistingTransactions() async throws {
        let txRepo = InMemoryTransactionRepository()
        let categoryRepo = InMemoryCategoryRepository()

        try await txRepo.save(transaction: transaction("comida", on: day(2026, 1, 5)))
        try await txRepo.save(transaction: transaction("comida", on: day(2026, 2, 9)))
        try await txRepo.save(transaction: transaction("comida", on: day(2026, 3, 1)))
        try await txRepo.save(transaction: transaction("transporte", on: day(2026, 2, 20)))

        let created = try await BackfillCategoriesUseCase(
            categoryRepository: categoryRepo, transactionRepository: txRepo
        ).execute()

        #expect(created == 2)

        // Most used first, which is the order the editor offers them in.
        let categories = try await categoryRepo.getActiveCategories()
        #expect(categories.map(\.name) == ["comida", "transporte"])

        let comida = categories.first!
        #expect(comida.usageCount == 3)
        // First and last use come from the transactions, not from now.
        #expect(comida.createdAt == day(2026, 1, 5))
        #expect(comida.lastUsedAt == day(2026, 3, 1))
    }

    @Test func skipsBlankAndMissingNames() async throws {
        let txRepo = InMemoryTransactionRepository()
        let categoryRepo = InMemoryCategoryRepository()

        try await txRepo.save(transaction: transaction(nil, on: day(2026, 1, 1)))
        try await txRepo.save(transaction: transaction("   ", on: day(2026, 1, 2)))
        try await txRepo.save(transaction: transaction("comida", on: day(2026, 1, 3)))

        let created = try await BackfillCategoriesUseCase(
            categoryRepository: categoryRepo, transactionRepository: txRepo
        ).execute()

        #expect(created == 1)
        #expect(try await categoryRepo.getAllCategories().map(\.name) == ["comida"])
    }

    @Test func doesNothingOnceTheTableHasRows() async throws {
        let txRepo = InMemoryTransactionRepository()
        let categoryRepo = InMemoryCategoryRepository()

        try await txRepo.save(transaction: transaction("comida", on: day(2026, 1, 3)))
        // Something the user already curated — a hidden category, say. The
        // backfill must not reintroduce it or touch the count.
        try await categoryRepo.save(category: minus.Category(
            id: UUID(), name: "viejo", isHidden: true, usageCount: 9,
            lastUsedAt: day(2025, 5, 5), createdAt: day(2025, 1, 1)
        ))

        let useCase = BackfillCategoriesUseCase(
            categoryRepository: categoryRepo, transactionRepository: txRepo
        )
        #expect(try await useCase.execute() == 0)
        // Safe to call again on every launch.
        #expect(try await useCase.execute() == 0)

        let all = try await categoryRepo.getAllCategories()
        #expect(all.count == 1)
        #expect(all.first?.name == "viejo")
        #expect(all.first?.usageCount == 9)
    }
}
