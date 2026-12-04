//
//  HistorySearchTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct HistorySearchTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func transaction(
        _ amount: Decimal,
        _ category: String?,
        note: String? = nil,
        on day: Date = Date(),
        isIncome: Bool = false,
        isRecurrent: Bool = false
    ) -> Transaction {
        Transaction(
            id: UUID(), amount: amount, createdAt: day,
            clientGeneratedId: UUID().uuidString, periodId: UUID(),
            recurrentFrequency: isRecurrent ? .MONTHLY : nil,
            subscriptionDay: isRecurrent ? 1 : nil,
            categoryId: UUID(), categoryName: category,
            isIncome: isIncome,
            extraNote: note
        )
    }

    // MARK: - Parsing

    @Test func findsAnAmountComparison() {
        #expect(HistorySearchParser.parse(">100").amount
                == AmountBound(comparison: .greaterThan, value: 100))
        #expect(HistorySearchParser.parse("<=50.5").amount
                == AmountBound(comparison: .lessOrEqual, value: Decimal(string: "50.5")!))
        #expect(HistorySearchParser.parse(">=1,200").amount
                == AmountBound(comparison: .greaterOrEqual, value: 1200))
    }

    @Test func aBareNumberIsText() {
        let filter = HistorySearchParser.parse("100")

        // Far more often part of a note than a comparison, and `>100` is there
        // for when it isn't.
        #expect(filter.amount == nil)
        #expect(filter.terms == ["100"])
    }

    @Test func keepsAQuotedRunTogether() {
        #expect(HistorySearchParser.parse("\"plan cel\"").terms == ["plan cel"])
        #expect(HistorySearchParser.parse("plan cel").terms == ["plan", "cel"])
    }

    @Test func foldsAccentsAndCase() {
        #expect(HistorySearchParser.parse("CAFÉ").terms == ["cafe"])
    }

    @Test func whatItCannotParseStaysText() {
        // A query it doesn't understand still finds things rather than failing.
        let filter = HistorySearchParser.parse("~weird~ 31/99/2026")
        #expect(filter.amount == nil)
        #expect(filter.day == nil)
        #expect(filter.terms.count == 2)
    }

    @Test func readsADateWrittenTheLocaleWay() {
        let locale = Locale(identifier: "en_US")
        let filter = HistorySearchParser.parse("12/25/2026", locale: locale)

        #expect(filter.day == calendar.startOfDay(for: date(2026, 12, 25)))
        #expect(filter.terms.isEmpty)
    }

    // MARK: - Matching

    @Test func textLooksAtCategoryAndNote() {
        let filter = HistorySearchParser.parse("cafe")

        #expect(filter.matches(transaction(50, "Café")))
        #expect(filter.matches(transaction(50, "comida", note: "en el cafe")))
        #expect(!filter.matches(transaction(50, "taxi", note: "al centro")))
    }

    @Test func everyTermHasToAppear() {
        let filter = HistorySearchParser.parse("cafe centro")

        #expect(filter.matches(transaction(50, "cafe", note: "centro")))
        // Narrowing as you type is the point: one term matching isn't enough.
        #expect(!filter.matches(transaction(50, "cafe", note: "norte")))
    }

    @Test func combinesTextWithAnAmount() {
        let filter = HistorySearchParser.parse("cafe >100")

        #expect(filter.matches(transaction(150, "cafe")))
        #expect(!filter.matches(transaction(50, "cafe")))
        #expect(!filter.matches(transaction(150, "taxi")))
    }

    @Test func narrowsByKind() {
        var filter = HistoryFilter()
        filter.kinds = [.income]

        #expect(filter.matches(transaction(100, "sueldo", isIncome: true)))
        #expect(!filter.matches(transaction(100, "comida")))
        #expect(!filter.matches(transaction(100, "netflix", isRecurrent: true)))
    }

    @Test func pickingTwoKindsMeansEither() {
        var filter = HistoryFilter()
        filter.kinds = [.income, .recurring]

        // Both, not neither — the mistake a naive `allSatisfy` would make.
        #expect(filter.matches(transaction(100, "sueldo", isIncome: true)))
        #expect(filter.matches(transaction(100, "netflix", isRecurrent: true)))
        #expect(!filter.matches(transaction(100, "comida")))
    }

    @Test func narrowsByDateRange() {
        var filter = HistoryFilter()
        let lower = calendar.startOfDay(for: date(2026, 6, 1))
        let upper = calendar.startOfDay(for: date(2026, 6, 30))
        filter.dateRange = lower...upper

        #expect(filter.matches(transaction(10, "a", on: date(2026, 6, 15))))
        // Both ends are inclusive.
        #expect(filter.matches(transaction(10, "a", on: date(2026, 6, 1))))
        #expect(filter.matches(transaction(10, "a", on: date(2026, 6, 30))))
        #expect(!filter.matches(transaction(10, "a", on: date(2026, 7, 1))))
    }

    @Test func narrowsByCategory() {
        var filter = HistoryFilter()
        filter.categories = ["comida", "taxi"]

        #expect(filter.matches(transaction(10, "taxi")))
        #expect(!filter.matches(transaction(10, "gym")))
        #expect(!filter.matches(transaction(10, nil)))
    }

    @Test func anEmptyFilterIsNotAFilter() {
        #expect(HistoryFilter().isEmpty)
        #expect(HistorySearchParser.parse("   ").isEmpty)
        #expect(!HistorySearchParser.parse("cafe").isEmpty)
    }

    @Test func onlyTheSheetsChoicesCountTowardsTheBadge() {
        var filter = HistorySearchParser.parse("cafe >100")
        // The text box is on screen already; counting it would double-report.
        #expect(filter.activeFilterCount == 0)

        filter.kinds = [.income]
        filter.categories = ["comida"]
        #expect(filter.activeFilterCount == 2)
    }
}
