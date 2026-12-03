//
//  SplitExpenseCalculatorTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct SplitExpenseCalculatorTests {
    private func outcome(
        _ input: String,
        _ categoryText: String,
        existing: Set<String> = []
    ) -> SplitOutcome {
        SplitExpenseCalculator.outcome(
            input: input,
            categoryText: categoryText,
            isExistingCategory: { existing.contains($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    // MARK: - When it is a split

    @Test func linesAmountsUpWithCategories() {
        #expect(outcome("80+20", "comida+taxi") == .split([
            ExpenseSplit(category: "comida", amount: 80),
            ExpenseSplit(category: "taxi", amount: 20)
        ]))
    }

    @Test func handlesMoreThanTwoParts() {
        #expect(outcome("10+20+30", "a+b+c") == .split([
            ExpenseSplit(category: "a", amount: 10),
            ExpenseSplit(category: "b", amount: 20),
            ExpenseSplit(category: "c", amount: 30)
        ]))
    }

    @Test func ignoresWhitespaceAroundTheParts() {
        #expect(outcome(" 80 + 20 ", " comida + taxi ") == .split([
            ExpenseSplit(category: "comida", amount: 80),
            ExpenseSplit(category: "taxi", amount: 20)
        ]))
    }

    // MARK: - When it is not

    @Test func asingleCategoryIsJustArithmetic() {
        // Without a `+` in the category field, `+` on the numpad keeps meaning
        // "add" — this is the case that would break the calculator.
        #expect(outcome("100+50", "comida") == .notSplit)
    }

    @Test func aCategoryThatAlreadyExistsWithAPlusIsNotASplit() {
        // Someone's category really is called "comida+bebida".
        #expect(outcome("100", "comida+bebida", existing: ["comida+bebida"]) == .notSplit)
    }

    @Test func anIncomeOrDecreaseIsNeverSplit() {
        #expect(outcome("+500", "a+b") == .notSplit)
        #expect(outcome("-500", "a+b") == .notSplit)
    }

    @Test func oneCategoryWithATrailingPlusIsNotYetASplit() {
        #expect(outcome("80", "comida+") == .notSplit)
    }

    // MARK: - When it doesn't add up

    @Test func reportsMismatchedCounts() {
        #expect(outcome("80+20+10", "comida+taxi") == .mismatch(amounts: 3, categories: 2))
        #expect(outcome("80", "comida+taxi") == .mismatch(amounts: 1, categories: 2))
    }

    @Test func rejectsAPartThatIsNotMoney() {
        #expect(outcome("80+", "comida+taxi") == .invalidAmount)
        #expect(outcome("80+0", "comida+taxi") == .invalidAmount)
    }

    @Test func evaluatesEachPartAsItsOwnExpression() {
        let result = SplitExpenseCalculator.outcome(
            input: "80*2+20",
            categoryText: "comida+taxi",
            evaluateTerm: { term in
                // Stand-in for the editor's evaluator.
                let parts = term.split(separator: "*").compactMap { Decimal(string: String($0)) }
                return parts.count == 2 ? parts[0] * parts[1] : Decimal(string: term)
            }
        )
        #expect(result == .split([
            ExpenseSplit(category: "comida", amount: 160),
            ExpenseSplit(category: "taxi", amount: 20)
        ]))
    }

    // MARK: - Live preview

    @Test func previewShowsGapsOnEitherSide() {
        let missingAmount = SplitExpenseCalculator.preview(input: "80", categoryText: "a+b")
        #expect(missingAmount.count == 2)
        #expect(missingAmount[0].amount == 80)
        #expect(missingAmount[1].amount == nil)
        #expect(missingAmount[1].category == "b")

        let missingCategory = SplitExpenseCalculator.preview(input: "80+20+5", categoryText: "a+b")
        #expect(missingCategory.count == 3)
        #expect(missingCategory[2].category == nil)
        #expect(missingCategory[2].amount == 5)
    }

    @Test func thereIsNoPreviewWhenItIsNotASplit() {
        #expect(SplitExpenseCalculator.preview(input: "100+50", categoryText: "comida").isEmpty)
        #expect(SplitExpenseCalculator.preview(input: "+500", categoryText: "a+b").isEmpty)
    }

    // MARK: - Typing helpers

    @Test func onlyTheLastCategoryIsBeingTyped() {
        #expect(SplitExpenseCalculator.lastCategoryQuery(in: "comida+ta") == "ta")
        #expect(SplitExpenseCalculator.lastCategoryQuery(in: "comida") == "comida")
        #expect(SplitExpenseCalculator.lastCategoryQuery(in: "comida+") == "")
    }

    @Test func pickingACategoryReplacesOnlyThatPart() {
        #expect(SplitExpenseCalculator.completingLastCategory(in: "comida+ta", with: "taxi")
                == "comida+taxi")
        #expect(SplitExpenseCalculator.completingLastCategory(in: "com", with: "comida")
                == "comida")
    }

    @Test func pickingLeavesAPlusWhileAmountsStillNeedACategory() {
        // Two amounts, one category so far: the next one is coming.
        #expect(SplitExpenseCalculator.afterPicking("comida", in: "com", input: "80+20")
                == "comida+")
        // Both sides balanced now, so nothing is appended.
        #expect(SplitExpenseCalculator.afterPicking("taxi", in: "comida+ta", input: "80+20")
                == "comida+taxi")
        // Not a split at all.
        #expect(SplitExpenseCalculator.afterPicking("comida", in: "com", input: "80")
                == "comida")
    }

    @Test func collapsesRunsOfPluses() {
        #expect(SplitExpenseCalculator.collapsingPluses("a++b") == "a+b")
        #expect(SplitExpenseCalculator.collapsingPluses("a+++b") == "a+b")
        #expect(SplitExpenseCalculator.collapsingPluses("+a") == "a")
        #expect(SplitExpenseCalculator.collapsingPluses("a+b") == "a+b")
    }
}
