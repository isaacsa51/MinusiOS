//
//  RecurringExpenseCalculatorTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct RecurringExpenseCalculatorTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func charge(
        _ amount: Decimal,
        _ frequency: RecurrentFrequency,
        from start: Date,
        until end: Date? = nil,
        subscriptionDay: Int? = nil,
        isDeleted: Bool = false
    ) -> Transaction {
        Transaction(
            id: UUID(), amount: amount, createdAt: start,
            clientGeneratedId: UUID().uuidString, periodId: UUID(),
            isDeleted: isDeleted,
            recurrentFrequency: frequency, recurrentEndDate: end,
            subscriptionDay: subscriptionDay,
            categoryId: UUID(), categoryName: "sub"
        )
    }

    // MARK: - Monthly equivalent

    @Test func normalizesEachCycleToAMonth() {
        let start = date(2026, 1, 1)
        let weekly = charge(100, .WEEKLY, from: start)
        let biweekly = charge(100, .BIWEEKLY, from: start)
        let monthly = charge(100, .MONTHLY, from: start)

        #expect(RecurringExpenseCalculator.monthlyEquivalent(of: [weekly]) == 433)
        #expect(RecurringExpenseCalculator.monthlyEquivalent(of: [biweekly]) == 217)
        #expect(RecurringExpenseCalculator.monthlyEquivalent(of: [monthly]) == 100)
    }

    @Test func aSingleScheduledChargeIsNotAMonthlyCommitment() {
        let once = charge(500, .ONCE, from: date(2026, 1, 10))
        #expect(RecurringExpenseCalculator.monthlyEquivalent(of: [once]) == 0)
    }

    @Test func sumsMixedCyclesAndRoundsToCents() {
        let start = date(2026, 1, 1)
        let total = RecurringExpenseCalculator.monthlyEquivalent(of: [
            charge(Decimal(string: "9.99")!, .WEEKLY, from: start),
            charge(Decimal(string: "15.50")!, .MONTHLY, from: start)
        ])

        // 9.99 × 4.33 = 43.2567, + 15.50 → 58.7567, rounded to 58.76.
        #expect(total == Decimal(string: "58.76"))
    }

    // MARK: - Due dates

    @Test func aMonthlyChargeOnTheThirtyFirstFallsOnTheLastDayOfAShortMonth() {
        let subscription = charge(100, .MONTHLY, from: date(2026, 1, 31), subscriptionDay: 31)

        #expect(RecurringExpenseCalculator.isDue(subscription, on: date(2026, 2, 28)))
        #expect(!RecurringExpenseCalculator.isDue(subscription, on: date(2026, 2, 27)))
        #expect(RecurringExpenseCalculator.isDue(subscription, on: date(2026, 3, 31)))
    }

    @Test func aWeeklyChargeStaysOnItsWeekday() {
        let subscription = charge(100, .WEEKLY, from: date(2026, 1, 5))

        #expect(RecurringExpenseCalculator.isDue(subscription, on: date(2026, 1, 12)))
        #expect(!RecurringExpenseCalculator.isDue(subscription, on: date(2026, 1, 13)))
    }

    @Test func aSingleChargeIsOnlyEverDueOnce() {
        let subscription = charge(100, .ONCE, from: date(2026, 1, 10))

        #expect(RecurringExpenseCalculator.isDue(subscription, on: date(2026, 1, 10)))
        #expect(!RecurringExpenseCalculator.isDue(subscription, on: date(2026, 2, 10)))
    }

    @Test func nothingIsDueAfterItsEndDate() {
        let subscription = charge(100, .WEEKLY, from: date(2026, 1, 5), until: date(2026, 1, 20))

        #expect(RecurringExpenseCalculator.isDue(subscription, on: date(2026, 1, 19)))
        #expect(!RecurringExpenseCalculator.isDue(subscription, on: date(2026, 1, 26)))
    }

    @Test func listsEveryChargeDateInAWindow() {
        let subscription = charge(100, .WEEKLY, from: date(2026, 1, 5))

        let dates = RecurringExpenseCalculator.chargeDates(
            for: subscription, from: date(2026, 1, 1), through: date(2026, 1, 31)
        )

        #expect(dates == [
            date(2026, 1, 5), date(2026, 1, 12), date(2026, 1, 19), date(2026, 1, 26)
        ])
    }

    // MARK: - Still running

    @Test func keepsOnlyTheChargesStillRunning() {
        let today = date(2026, 6, 1)
        let running = charge(100, .MONTHLY, from: date(2026, 1, 1))
        let endingToday = charge(100, .MONTHLY, from: date(2026, 1, 1), until: today)
        let ended = charge(100, .MONTHLY, from: date(2026, 1, 1), until: date(2026, 5, 1))
        let deleted = charge(100, .MONTHLY, from: date(2026, 1, 1), isDeleted: true)
        let oneOff = Transaction(
            id: UUID(), amount: 10, createdAt: today, clientGeneratedId: "x",
            periodId: UUID(), categoryId: UUID(), categoryName: "coffee"
        )

        let active = RecurringExpenseCalculator.active(
            in: [running, endingToday, ended, deleted, oneOff], on: today
        )

        // A charge ending today is still owed today.
        #expect(Set(active.map(\.id)) == [running.id, endingToday.id])
    }
}
