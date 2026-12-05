//
//  PeriodKeyTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct PeriodKeyTests {
    @Test func splitAmountAppliesDailyRateAcrossWindow() {
        let period = PeriodKey(
            id: UUID(),
            startDate: Date(timeIntervalSince1970: 0),
            endDate: nil,
            mappingNode: .activeBucket,
            totalBudget: 500,
            currency: "USD",
            remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly,
            daysInPeriod: 10
        )

        let daily = period.splitAmount(for: .daily, dailyRate: 50, referenceDate: period.startDate)
        #expect(daily == 50)

        let weekly = period.splitAmount(for: .weekly, dailyRate: 50, referenceDate: period.startDate)
        #expect(weekly == 350)
    }

    @Test func splitAmountClampsWindowToRemainingDaysInPeriod() {
        let period = PeriodKey(
            id: UUID(),
            startDate: Date(timeIntervalSince1970: 0),
            endDate: nil,
            mappingNode: .activeBucket,
            totalBudget: 100,
            currency: "USD",
            remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly,
            daysInPeriod: 5
        )

        let weekly = period.splitAmount(for: .weekly, dailyRate: 20, referenceDate: period.startDate)
        #expect(weekly == 100)
    }

    @Test func splitAmountAddsCarryOverBonusOnlyInFirstWindow() {
        let start = Date(timeIntervalSince1970: 0)
        let period = PeriodKey(
            id: UUID(),
            startDate: start,
            endDate: nil,
            mappingNode: .activeBucket,
            totalBudget: 500,
            currency: "USD",
            remainingStrategy: .ADD_TO_FIRST_DAY,
            periodType: .monthly,
            daysInPeriod: 10,
            carryOverAmount: 20
        )

        let firstDay = period.splitAmount(for: .daily, dailyRate: 48, referenceDate: start)
        #expect(firstDay == 68)

        let laterDay = Calendar.current.date(byAdding: .day, value: 5, to: start)!
        let laterDayAmount = period.splitAmount(for: .daily, dailyRate: 48, referenceDate: laterDay)
        #expect(laterDayAmount == 48)
    }

    @Test func effectiveEndDateReturnsExplicitEndDateWhenSet() {
        let start = Date(timeIntervalSince1970: 0)
        let end = Calendar.current.date(byAdding: .day, value: 20, to: start)!
        let period = PeriodKey(
            id: UUID(), startDate: start, endDate: end, mappingNode: .activeBucket,
            totalBudget: 100, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        )
        #expect(period.effectiveEndDate == end)
    }

    @Test func effectiveEndDateFallsBackToComputedEndWhenNil() {
        let start = Date(timeIntervalSince1970: 0)
        let period = PeriodKey(
            id: UUID(), startDate: start, endDate: nil, mappingNode: .activeBucket,
            totalBudget: 300, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .weekly, daysInPeriod: 7
        )
        let expected = Calendar.current.date(byAdding: .day, value: 6, to: start)!
        #expect(Calendar.current.isDate(period.effectiveEndDate, inSameDayAs: expected))
    }

    @Test func windowDaysMatchesTheModeAndCapsAtThePeriodLength() {
        let period = PeriodKey(
            id: UUID(), startDate: Date(timeIntervalSince1970: 0), endDate: nil,
            mappingNode: .activeBucket, totalBudget: 500, currency: "USD",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .monthly, daysInPeriod: 10
        )

        #expect(period.windowDays(for: .daily) == 1)
        #expect(period.windowDays(for: .weekly) == 7)
        // Both the biweekly and monthly windows clamp to the 10-day period.
        #expect(period.windowDays(for: .biweekly) == 10)
        #expect(period.windowDays(for: .monthly) == 10)
    }

    @Test func isFirstWindowCoversExactlyTheOpeningWindow() {
        let start = Date(timeIntervalSince1970: 0)
        let period = PeriodKey(
            id: UUID(), startDate: start, endDate: nil, mappingNode: .activeBucket,
            totalBudget: 500, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        )
        let calendar = Calendar.current
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: start)!
        }

        #expect(period.isFirstWindow(for: .daily, referenceDate: start))
        #expect(period.isFirstWindow(for: .daily, referenceDate: day(1)) == false)

        #expect(period.isFirstWindow(for: .weekly, referenceDate: day(6)))
        #expect(period.isFirstWindow(for: .weekly, referenceDate: day(7)) == false)

        // Before the period even starts is not its first window.
        #expect(period.isFirstWindow(for: .daily, referenceDate: day(-1)) == false)
    }

    @Test func effectiveEndDateHonoursADaysInPeriodBelowThePeriodTypeMinimum() {
        let start = Date(timeIntervalSince1970: 0)
        // A 14-day window that still calls itself monthly: the stored length
        // wins, rather than being rounded up to a month.
        let period = PeriodKey(
            id: UUID(), startDate: start, endDate: nil, mappingNode: .activeBucket,
            totalBudget: 1000, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 14
        )
        let expected = Calendar.current.date(byAdding: .day, value: 13, to: start)!
        #expect(Calendar.current.isDate(period.effectiveEndDate, inSameDayAs: expected))
    }

    // MARK: - Open periods

    @Test func anOpenPeriodsEffectiveEndRollsWithTheReferenceDate() {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        let reference = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!

        let period = PeriodKey(
            id: UUID(), startDate: start, endDate: nil, mappingNode: .activeBucket,
            totalBudget: 5000, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .open, daysInPeriod: 1
        )

        // Without this, everything scoped to the period — heatmap, analytics
        // range, the reserve window — would stop at day one.
        #expect(period.effectiveEndDate(asOf: reference) == reference)
    }

    @Test func anOpenPeriodsEffectiveEndIgnoresAStaleStoredEnd() {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        let stale = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let reference = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!

        let period = PeriodKey(
            id: UUID(), startDate: start, endDate: stale, mappingNode: .activeBucket,
            totalBudget: 5000, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .open, daysInPeriod: 30
        )

        #expect(period.effectiveEndDate(asOf: reference) == reference)
    }

    @Test func anOpenPeriodsWindowIsTheWholePeriod() {
        let period = PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 5000, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .open, daysInPeriod: 45
        )

        // An open budget shows its balance, not a slice of it.
        #expect(period.windowDays(for: .open) == 45)
        #expect(!BudgetPeriod.pillWindows.contains(.open))
    }
}

struct BudgetPeriodWindowsTests {
    @Test func shortPeriodOffersOnlyDaily() {
        #expect(BudgetPeriod.windows(forDays: 1) == [.daily])
        #expect(BudgetPeriod.windows(forDays: 6) == [.daily])
    }

    @Test func weekLongPeriodStopsAtWeekly() {
        // The crux: a seven-day budget must not offer biweekly or monthly —
        // both would be clamped to seven days and print the same amount.
        #expect(BudgetPeriod.windows(forDays: 7) == [.daily, .weekly])
        #expect(BudgetPeriod.windows(forDays: 13) == [.daily, .weekly])
    }

    @Test func fortnightAddsBiweekly() {
        #expect(BudgetPeriod.windows(forDays: 14) == [.daily, .weekly, .biweekly])
        #expect(BudgetPeriod.windows(forDays: 29) == [.daily, .weekly, .biweekly])
    }

    @Test func monthAddsMonthly() {
        #expect(BudgetPeriod.windows(forDays: 30) == [.daily, .weekly, .biweekly, .monthly])
        #expect(BudgetPeriod.windows(forDays: 31) == [.daily, .weekly, .biweekly, .monthly])
    }

    @Test func everyOfferedWindowFitsThePeriod() {
        // Each offered window must cover a distinct number of days once
        // `windowDays(for:)` clamps it, which is the whole point of the filter.
        for days in 1...45 {
            let period = PeriodKey(
                id: UUID(),
                startDate: Date(timeIntervalSince1970: 0),
                endDate: nil,
                mappingNode: .activeBucket,
                totalBudget: 500,
                currency: "USD",
                remainingStrategy: .SPLIT_EQUALLY,
                periodType: .monthly,
                daysInPeriod: days
            )
            let spans = BudgetPeriod.windows(forDays: days).map { period.windowDays(for: $0) }
            #expect(spans == Array(Set(spans)).sorted(), "duplicate window span for \(days) days")
        }
    }
}
