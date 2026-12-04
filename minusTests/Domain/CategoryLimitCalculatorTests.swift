//
//  CategoryLimitCalculatorTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

// `Category` is qualified throughout: the Testing module exports one too,
// so the bare name is ambiguous inside the test target.

struct CategoryLimitCalculatorTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func category(_ name: String, limit: CategoryLimit?) -> minus.Category {
        minus.Category(id: UUID(), name: name, createdAt: Date(), limit: limit)
    }

    private func spend(
        _ amount: Decimal,
        on day: Date,
        category: String,
        isRecurrent: Bool = false,
        isAdjustment: Bool = false,
        isIncome: Bool = false,
        isDeleted: Bool = false
    ) -> Transaction {
        Transaction(
            id: UUID(), amount: amount, createdAt: day,
            clientGeneratedId: UUID().uuidString, periodId: UUID(),
            isDeleted: isDeleted,
            recurrentFrequency: isRecurrent ? .MONTHLY : nil,
            subscriptionDay: isRecurrent ? 1 : nil,
            categoryId: UUID(), categoryName: category,
            isIncome: isIncome,
            isAdjustment: isAdjustment
        )
    }

    private func statuses(
        _ categories: [minus.Category],
        _ transactions: [Transaction],
        today: Date
    ) -> [CategoryLimitStatus] {
        CategoryLimitCalculator.statuses(
            of: categories,
            in: transactions,
            periodStart: date(2026, 6, 1),
            periodEnd: date(2026, 6, 30),
            today: today
        )
    }

    // MARK: - What counts

    @Test func countsOnlyDiscretionarySpendingOnThatCategory() {
        let today = date(2026, 6, 15)
        let result = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .PERIOD))],
            [
                spend(100, on: date(2026, 6, 5), category: "comida"),
                spend(50, on: date(2026, 6, 6), category: "transporte"),
                spend(200, on: date(2026, 6, 7), category: "comida", isRecurrent: true),
                spend(300, on: date(2026, 6, 8), category: "comida", isAdjustment: true),
                spend(400, on: date(2026, 6, 9), category: "comida", isIncome: true),
                spend(500, on: date(2026, 6, 10), category: "comida", isDeleted: true)
            ],
            today: today
        )

        // Only the 100: a recurring charge isn't a choice the limit can curb,
        // and an adjustment doesn't buy anything.
        #expect(result.first?.spent == 100)
        #expect(result.first?.remaining == 900)
    }

    @Test func reportsNothingWhenNoCategoryHasALimit() {
        #expect(statuses(
            [category("comida", limit: nil)],
            [spend(100, on: date(2026, 6, 5), category: "comida")],
            today: date(2026, 6, 15)
        ).isEmpty)
    }

    // MARK: - Windows

    @Test func aPeriodLimitCoversTheWholePeriod() {
        let result = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .PERIOD))],
            [
                spend(100, on: date(2026, 6, 1), category: "comida"),
                spend(100, on: date(2026, 6, 30), category: "comida"),
                spend(999, on: date(2026, 5, 31), category: "comida"),
                spend(999, on: date(2026, 7, 1), category: "comida")
            ],
            today: date(2026, 6, 15)
        )

        #expect(result.first?.spent == 200)
        #expect(result.first?.windowStart == date(2026, 6, 1))
        #expect(result.first?.windowEnd == date(2026, 6, 30))
    }

    @Test func aWeeklyLimitCoversSevenDays() {
        let today = date(2026, 6, 17)
        let result = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .WEEKLY))],
            [spend(100, on: today, category: "comida")],
            today: today
        )

        let status = result.first
        #expect(status?.spent == 100)
        #expect(calendar.dateComponents(
            [.day], from: status!.windowStart, to: status!.windowEnd
        ).day == 6)
        // It contains today and starts on the locale's first weekday.
        #expect(status!.windowStart <= today && today <= status!.windowEnd)
        #expect(calendar.component(.weekday, from: status!.windowStart) == calendar.firstWeekday)
    }

    // MARK: - Pace

    @Test func spendingPastTheLimitIsOver() {
        let result = statuses(
            [category("comida", limit: CategoryLimit(amount: 100, unit: .PERIOD))],
            [spend(150, on: date(2026, 6, 2), category: "comida")],
            today: date(2026, 6, 15)
        )

        #expect(result.first?.pace == .over)
        #expect(result.first?.remaining == -50)
    }

    @Test func spendingInStepWithTheWindowIsOnTrack() {
        // Half the period gone, half the limit used.
        let result = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .PERIOD))],
            [spend(500, on: date(2026, 6, 2), category: "comida")],
            today: date(2026, 6, 15)
        )

        #expect(result.first?.pace == .onTrack)
    }

    @Test func burningThroughItFasterThanTheWindowIsAhead() {
        // Two days in, 70% spent.
        let result = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .PERIOD))],
            [spend(700, on: date(2026, 6, 1), category: "comida")],
            today: date(2026, 6, 2)
        )

        #expect(result.first?.pace == .ahead)
    }

    @Test func nearlySpentCountsAsAheadEvenLateInTheWindow() {
        // The window agrees — 29 of 30 days gone — but 95% is close enough to
        // the edge to be worth flagging.
        let result = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .PERIOD))],
            [spend(950, on: date(2026, 6, 2), category: "comida")],
            today: date(2026, 6, 29)
        )

        #expect(result.first?.pace == .ahead)
    }

    // MARK: - What the editor projects

    @Test func projectsTheAmountBeingTyped() {
        let status = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .PERIOD))],
            [spend(400, on: date(2026, 6, 2), category: "comida")],
            today: date(2026, 6, 15)
        ).first!

        #expect(status.projectedFraction() == 0.4)
        #expect(status.projectedFraction(pending: 200) == 0.6)
        // The bar stops at full rather than running off.
        #expect(status.projectedFraction(pending: 5000) == 1)
    }

    @Test func saysByHowMuchTheTypedAmountWouldGoOver() {
        let status = statuses(
            [category("comida", limit: CategoryLimit(amount: 1000, unit: .PERIOD))],
            [spend(900, on: date(2026, 6, 2), category: "comida")],
            today: date(2026, 6, 15)
        ).first!

        #expect(status.overBy(pending: 50) == nil)
        #expect(status.overBy(pending: 250) == 150)
        #expect(status.overBy(pending: nil) == nil)
    }
}
