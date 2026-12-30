//
//  CategoryQuickPickTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

@MainActor
struct CategoryQuickPickTests {
    /// Most used first: Taxi, Café, Comida.
    private func makeViewModel() async throws -> EditorViewModel {
        let categories = InMemoryCategoryRepository()
        for (name, uses) in [("Taxi", 9), ("Café", 5), ("Comida", 1)] {
            try await categories.save(category: minus.Category(
                id: UUID(), name: name, usageCount: uses, createdAt: Date()
            ))
        }
        let viewModel = EditorViewModel(
            transactionRepo: InMemoryTransactionRepository(),
            periodRepo: InMemoryPeriodRepository(),
            categoryRepo: categories
        )
        await viewModel.loadSavedCategories()
        return viewModel
    }

    private func names(_ viewModel: EditorViewModel, alphabetically: Bool = false) -> [String] {
        viewModel.quickPickCategories(alphabetically: alphabetically).map(\.name)
    }

    @Test func anEmptyFieldListsEverythingMostUsedFirst() async throws {
        #expect(names(try await makeViewModel()) == ["Taxi", "Café", "Comida"])
    }

    @Test func itCanBeSortedAlphabetically() async throws {
        #expect(names(try await makeViewModel(), alphabetically: true) == ["Café", "Comida", "Taxi"])
    }

    @Test func typingNarrowsItDownIgnoringCaseAndAccents() async throws {
        let viewModel = try await makeViewModel()
        viewModel.categoryText = "cafe"
        #expect(names(viewModel) == ["Café"])
        viewModel.categoryText = "zzz"
        #expect(names(viewModel).isEmpty)
    }

    @Test func aCategoryAlreadyChosenListsEverythingAgain() async throws {
        let viewModel = try await makeViewModel()
        viewModel.categoryText = "Taxi"
        #expect(names(viewModel).count == 3)
    }

    @Test func aSplitSearchesItsLastNameAndLeavesOutTheRest() async throws {
        let viewModel = try await makeViewModel()
        viewModel.categoryText = "Taxi+"
        #expect(names(viewModel) == ["Café", "Comida"])
        viewModel.categoryText = "Taxi+com"
        #expect(names(viewModel) == ["Comida"])
    }
}
