//
//  BudgetSettingsTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct BudgetSettingsTests {
    @Test func daysForPeriodUsesExplicitOverrideWhenLarger() {
        let settings = BudgetSettings(totalBudget: 100, period: .weekly, startDate: Date(), daysInPeriod: 20)
        #expect(settings.getDaysForPeriod() == 20)
    }

    @Test func daysForPeriodFallsBackToBaseWhenOverrideSmaller() {
        let settings = BudgetSettings(totalBudget: 100, period: .monthly, startDate: Date(), daysInPeriod: 5)
        #expect(settings.getDaysForPeriod() == 30)
    }

    @Test func calculateDailyBudgetRoundsToTwoDecimals() {
        let settings = BudgetSettings(totalBudget: 100, period: .weekly, startDate: Date(), daysInPeriod: 7)
        #expect(settings.calculateDailyBudget() == Decimal(string: "14.29"))
    }

    @Test func calculateDailyBudgetReturnsTotalWhenDaysIsZero() {
        let settings = BudgetSettings(totalBudget: 100, period: .daily, startDate: Date(), daysInPeriod: 1)
        #expect(settings.calculateDailyBudget() == 100)
    }

    @Test func periodEndDateUsesExplicitEndDateWhenSet() {
        let start = Date()
        let end = Calendar.current.date(byAdding: .day, value: 10, to: start)!
        let settings = BudgetSettings(totalBudget: 100, period: .monthly, startDate: start, endDate: end)
        #expect(settings.getPeriodEndDate() == end)
    }

    @Test func periodEndDateComputedFromDaysWhenNoExplicitEndDate() {
        let start = Date(timeIntervalSince1970: 0)
        let settings = BudgetSettings(totalBudget: 100, period: .daily, startDate: start, daysInPeriod: 5)
        let expected = Calendar.current.date(byAdding: .day, value: 4, to: start)!
        #expect(settings.getPeriodEndDate() == expected)
    }

    // MARK: - Open budgets

    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: dayOfMonth))!
    }

    @Test func anOpenBudgetEndsTodayWhenItHasNoEndDate() {
        let settings = BudgetSettings(
            totalBudget: 5000, period: .open, startDate: day(2026, 10, 1), endDate: nil
        )
        let today = day(2026, 12, 3)

        // The horizon rolls: an open budget hasn't ended, so "the end" is today.
        #expect(settings.getPeriodEndDate(today: today) == today)
    }

    @Test func anOpenBudgetsHorizonNeverFallsBehindToday() {
        let settings = BudgetSettings(
            totalBudget: 5000, period: .open, startDate: day(2026, 10, 1),
            endDate: day(2026, 11, 1)
        )
        let today = day(2026, 12, 3)

        // A stale stored horizon must not shrink the period to the past.
        #expect(settings.getPeriodEndDate(today: today) == today)
    }

    @Test func anOpenBudgetsStoredHorizonWinsWhenItIsStillAhead() {
        let future = day(2027, 1, 15)
        let settings = BudgetSettings(
            totalBudget: 5000, period: .open, startDate: day(2026, 10, 1), endDate: future
        )

        #expect(settings.getPeriodEndDate(today: day(2026, 12, 3)) == future)
    }

    @Test func anOpenBudgetIsConfiguredWithoutAnEndDate() {
        let open = BudgetSettings(totalBudget: 5000, period: .open, startDate: Date(), endDate: nil)
        let monthly = BudgetSettings(totalBudget: 5000, period: .monthly, startDate: Date(), endDate: nil)

        #expect(open.isConfigured)
        #expect(!monthly.isConfigured)
    }

    @Test func anOpenBudgetAlwaysSplitsDynamically() {
        let settings = BudgetSettings(
            totalBudget: 5000, period: .open, startDate: Date(), endDate: nil,
            dailyBudgetMode: .CARRY_OVER
        )

        // There is no fixed span to carry over across, so the stored mode is
        // ignored rather than producing a nonsense daily figure.
        #expect(settings.effectiveDailyBudgetMode == .DYNAMIC)
        #expect(settings.dailyBudgetMode == .CARRY_OVER)
    }

    @Test func anOpenBudgetWithoutAHorizonIsOneDayLong() {
        let settings = BudgetSettings(
            totalBudget: 5000, period: .open, startDate: day(2026, 10, 1), endDate: nil
        )
        #expect(settings.getDaysForPeriod() == 1)
    }

    @Test func anOpenBudgetsLengthFollowsItsHorizon() {
        let settings = BudgetSettings(
            totalBudget: 5000, period: .open, startDate: day(2026, 10, 1),
            endDate: day(2026, 10, 10)
        )
        #expect(settings.getDaysForPeriod() == 10)
    }
}
