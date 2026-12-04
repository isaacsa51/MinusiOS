//
//  CategorySuggestionRankerTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

// `Category` is qualified throughout: the Testing module exports one too,
// so the bare name is ambiguous inside the test target.

struct CategorySuggestionRankerTests {
    private let calendar = Calendar.current

    private func at(_ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: hour))!
    }

    private func category(_ name: String) -> minus.Category {
        minus.Category(id: UUID(), name: name, createdAt: Date())
    }

    private func spend(
        _ amount: Decimal,
        _ category: String,
        at hour: Int,
        isRecurrent: Bool = false,
        isAdjustment: Bool = false,
        isIncome: Bool = false,
        isDeleted: Bool = false
    ) -> Transaction {
        Transaction(
            id: UUID(), amount: amount, createdAt: at(hour),
            clientGeneratedId: UUID().uuidString, periodId: UUID(),
            isDeleted: isDeleted,
            recurrentFrequency: isRecurrent ? .MONTHLY : nil,
            subscriptionDay: isRecurrent ? 1 : nil,
            categoryId: UUID(), categoryName: category,
            isIncome: isIncome,
            isAdjustment: isAdjustment
        )
    }

    @Test func putsWhatYouUsuallyBuyAtThisHourFirst() {
        let ranked = CategorySuggestionRanker.rank(
            [category("cena"), category("desayuno")],
            history: [
                spend(100, "desayuno", at: 8),
                spend(100, "desayuno", at: 9),
                spend(100, "cena", at: 21)
            ],
            typedAmount: nil,
            now: at(9)
        )

        #expect(ranked.map(\.name) == ["desayuno", "cena"])
    }

    @Test func theHourWindowWrapsAroundMidnight() {
        let ranked = CategorySuggestionRanker.rank(
            [category("dia"), category("noche")],
            history: [
                spend(100, "noche", at: 23),
                spend(100, "dia", at: 14)
            ],
            typedAmount: nil,
            now: at(0)
        )

        // 23:00 is an hour from midnight, not twenty-three.
        #expect(ranked.map(\.name) == ["noche", "dia"])
    }

    @Test func aFamiliarAmountOutweighsAFamiliarHour() {
        let ranked = CategorySuggestionRanker.rank(
            [category("cafe"), category("super")],
            history: [
                // Right hour, wrong amount: one point.
                spend(1200, "cafe", at: 9),
                // Wrong hour, spot-on amount: two points.
                spend(50, "super", at: 20)
            ],
            typedAmount: 50,
            now: at(9)
        )

        #expect(ranked.map(\.name) == ["super", "cafe"])
    }

    @Test func ignoresWhatTheUserDidNotTypeByHand() {
        let ranked = CategorySuggestionRanker.rank(
            [category("a"), category("b")],
            history: [
                spend(100, "b", at: 9, isRecurrent: true),
                spend(100, "b", at: 9, isAdjustment: true),
                spend(100, "b", at: 9, isIncome: true),
                spend(100, "b", at: 9, isDeleted: true),
                spend(100, "a", at: 9)
            ],
            typedAmount: nil,
            now: at(9)
        )

        // Only the plain expense counts, so "a" wins despite "b" appearing
        // four times.
        #expect(ranked.map(\.name) == ["a", "b"])
    }

    @Test func keepsTheExistingOrderWhenNothingScores() {
        let categories = [category("uno"), category("dos"), category("tres")]

        let ranked = CategorySuggestionRanker.rank(
            categories,
            history: [spend(100, "uno", at: 3)],   // nowhere near 15:00
            typedAmount: nil,
            now: at(15)
        )

        #expect(ranked.map(\.name) == ["uno", "dos", "tres"])
    }

    @Test func tiesKeepTheOrderTheyCameIn() {
        let ranked = CategorySuggestionRanker.rank(
            [category("primera"), category("segunda")],
            history: [
                spend(100, "primera", at: 9),
                spend(100, "segunda", at: 9)
            ],
            typedAmount: nil,
            now: at(9)
        )

        // Both score the same; without a stable sort the chips would reshuffle
        // on every keystroke.
        #expect(ranked.map(\.name) == ["primera", "segunda"])
    }

    @Test func anUnknownCategoryInHistoryIsIgnored() {
        let ranked = CategorySuggestionRanker.rank(
            [category("a")],
            history: [spend(100, "borrada", at: 9)],
            typedAmount: nil,
            now: at(9)
        )

        #expect(ranked.map(\.name) == ["a"])
    }
}
