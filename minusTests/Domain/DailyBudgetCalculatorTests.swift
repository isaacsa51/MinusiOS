//
//  DailyBudgetCalculatorTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct DailyBudgetCalculatorTests {
    private let calendar = Calendar.current
    /// 10-day period, 1000 budget, so the flat share is a clean 100/day.
    private let start = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 UTC

    private func makePeriod(
        mode: DailyBudgetMode,
        totalBudget: Decimal = 1000,
        days: Int = 10,
        carryOverAmount: Decimal = 0,
        decisions: [String: DailySurplusDecision] = [:]
    ) -> PeriodKey {
        PeriodKey(
            id: UUID(), startDate: start, endDate: nil, mappingNode: .activeBucket,
            totalBudget: totalBudget, currency: "USD", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: days,
            carryOverAmount: carryOverAmount, externalId: nil,
            dailyMode: mode, surplusDecisions: decisions
        )
    }

    private func day(_ offset: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: start)!)
    }

    private func spend(_ pairs: [(Int, Decimal)]) -> [Date: Decimal] {
        Dictionary(uniqueKeysWithValues: pairs.map { (day($0.0), $0.1) })
    }

    // MARK: - Same every day

    @Test func staticModeNeverMoves() {
        let period = makePeriod(mode: .STATIC)

        let dayOne = DailyBudgetCalculator.breakdown(period: period, referenceDate: day(0))
        // Day 5 after heavy overspending — still the same flat share.
        let later = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 400), (1, 300)]), referenceDate: day(5)
        )

        #expect(dayOne.dailyAmount == 100)
        #expect(later.dailyAmount == 100)
        #expect(later.carriedIn == 0)
    }

    // MARK: - Rebalanced daily

    @Test func dynamicModeSpreadsWhatIsLeftOverTheDaysLeft() {
        let period = makePeriod(mode: .DYNAMIC)

        // Day 3, 400 spent over the first three days: 600 left over 7 days.
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period,
            spentByDay: spend([(0, 150), (1, 150), (2, 100)]),
            referenceDate: day(3)
        )

        #expect(breakdown.dailyAmount == Decimal(600) / Decimal(7))
        #expect(breakdown.carriedIn == 0)
    }

    @Test func dynamicModeDropsTheDailyAmountAfterOverspending() {
        let period = makePeriod(mode: .DYNAMIC)
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 500)]), referenceDate: day(1)
        )
        // 500 left across the 9 remaining days.
        #expect(breakdown.dailyAmount < 100)
        #expect(breakdown.dailyAmount == Decimal(500) / Decimal(9))
    }

    // MARK: - Saved for later

    @Test func carryOverModeAccumulatesWhatWasNotSpent() {
        let period = makePeriod(mode: .CARRY_OVER)

        // Three days at 100, nothing spent: day four has all of it available.
        let untouched = DailyBudgetCalculator.breakdown(period: period, referenceDate: day(3))
        #expect(untouched.baseDaily == 100)
        #expect(untouched.carriedIn == 300)
        #expect(untouched.dailyAmount == 400)

        // Spending 60 on day one leaves 40 riding along.
        let partlySpent = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 60)]), referenceDate: day(1)
        )
        #expect(partlySpent.dailyAmount == 140)
    }

    @Test func carryOverModeCarriesDebtForward() {
        let period = makePeriod(mode: .CARRY_OVER)
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 250)]), referenceDate: day(1)
        )
        // Earned 100, spent 250, so day two starts 150 down.
        #expect(breakdown.carriedIn == -150)
        #expect(breakdown.dailyAmount == -50)
    }

    // MARK: - Your call each day

    @Test func askMeHoldsSurplusUntilTheUserDecides() {
        let period = makePeriod(mode: .ASK_ME)
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 40)]), referenceDate: day(1)
        )

        // 60 unspent on day one is pending, so today is still just the base.
        #expect(breakdown.pendingSurplus == 60)
        #expect(breakdown.undecidedDays == [day(0)])
        #expect(breakdown.dailyAmount == 100)
    }

    @Test func askMeCarriesSurplusIntoTodayWhenChosen() {
        let period = makePeriod(
            mode: .ASK_ME,
            decisions: [PeriodKey.dayKey(day(0)): .carryToToday]
        )
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 40)]), referenceDate: day(1)
        )

        #expect(breakdown.pendingSurplus == 0)
        #expect(breakdown.carriedIn == 60)
        #expect(breakdown.dailyAmount == 160)
    }

    @Test func askMeSpreadsSurplusOverTheDaysLeftWhenChosen() {
        let period = makePeriod(
            mode: .ASK_ME,
            decisions: [PeriodKey.dayKey(day(0)): .spreadOverRemaining]
        )
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 40)]), referenceDate: day(1)
        )

        // 60 spread across the 9 days left lifts the base, nothing lands today.
        #expect(breakdown.carriedIn == 0)
        #expect(breakdown.baseDaily == 100 + Decimal(60) / Decimal(9))
    }

    @Test func askMeAlwaysSpreadsOverspendingWithoutAsking() {
        let period = makePeriod(mode: .ASK_ME)
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 190)]), referenceDate: day(1)
        )

        // 90 over budget, spread across the 9 days left: no question asked.
        #expect(breakdown.pendingSurplus == 0)
        #expect(breakdown.undecidedDays.isEmpty)
        #expect(breakdown.baseDaily == 100 - Decimal(90) / Decimal(9))
        #expect(breakdown.dailyAmount == 90)
    }

    @Test func askMeAccumulatesSeveralUndecidedDays() {
        let period = makePeriod(mode: .ASK_ME)
        let breakdown = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 40), (1, 70)]), referenceDate: day(2)
        )

        #expect(breakdown.pendingSurplus == 90) // 60 then 30
        #expect(breakdown.undecidedDays == [day(0), day(1)])
    }

    @Test func applyingOneChoiceSettlesEveryUndecidedDay() {
        let period = makePeriod(mode: .ASK_ME)
        let before = DailyBudgetCalculator.breakdown(
            period: period, spentByDay: spend([(0, 40), (1, 70)]), referenceDate: day(2)
        )

        let decisions = DailyBudgetCalculator.decisions(
            applying: .carryToToday, to: before.undecidedDays, existing: [:]
        )
        let after = DailyBudgetCalculator.breakdown(
            period: makePeriod(mode: .ASK_ME, decisions: decisions),
            spentByDay: spend([(0, 40), (1, 70)]),
            referenceDate: day(2)
        )

        #expect(decisions.count == 2)
        #expect(after.pendingSurplus == 0)
        // Carrying compounds: day one's unspent 60 rolls into day two, which
        // then only uses 70 of its 160 and passes 90 on to today.
        #expect(after.carriedIn == 90)
        // 300 earned over three days less 110 spent, all still available.
        #expect(after.dailyAmount == 190)
    }

    // MARK: - Shared pool rules

    @Test func reservedChargesLeaveThePoolBeforeAnyModeDividesIt() {
        for mode in [DailyBudgetMode.STATIC, .DYNAMIC, .CARRY_OVER, .ASK_ME] {
            let breakdown = DailyBudgetCalculator.breakdown(
                period: makePeriod(mode: mode), reserved: 500, referenceDate: day(0)
            )
            #expect(breakdown.baseDaily == 50, "mode \(mode.rawValue)")
        }
    }

    @Test func theDayOneLumpIsNotPartOfTheDividedPool() {
        // 200 of the 1000 is handed out on day one by splitAmount, so only 800
        // is spread here.
        let breakdown = DailyBudgetCalculator.breakdown(
            period: makePeriod(mode: .STATIC, carryOverAmount: 200), referenceDate: day(0)
        )
        #expect(breakdown.baseDaily == 80)
    }

    @Test func daysBeyondThePeriodDoNotKeepShrinkingTheWindow() {
        let period = makePeriod(mode: .DYNAMIC)
        let breakdown = DailyBudgetCalculator.breakdown(period: period, referenceDate: day(40))
        // Clamped to the last day, so the last day's whole share is available.
        #expect(breakdown.dailyAmount == 1000)
    }
}
