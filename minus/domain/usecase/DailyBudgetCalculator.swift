//
//  DailyBudgetCalculator.swift
//  minus
//

import Foundation

/// Today's spending allowance, broken into the parts the pill and the formula
/// sheet need to explain it.
struct DailyBudgetBreakdown {
    /// The per-day rate. Multiplying this by a pill window (week, biweek…) is
    /// meaningful; `carriedIn` is not, which is why they're kept apart.
    let baseDaily: Decimal
    /// A lump that has accumulated into today — the `CARRY_OVER` pot, or the
    /// surplus an `ASK_ME` decision carried forward. Added once, never scaled.
    let carriedIn: Decimal
    /// `ASK_ME` only: surplus from past days the user hasn't ruled on yet. Not
    /// spendable until they choose, and what the pill offers them.
    let pendingSurplus: Decimal
    /// `ASK_ME` only: the past days making up `pendingSurplus`.
    let undecidedDays: [Date]

    var dailyAmount: Decimal { baseDaily + carriedIn }

    static let zero = DailyBudgetBreakdown(
        baseDaily: 0, carriedIn: 0, pendingSurplus: 0, undecidedDays: []
    )
}

/// Turns a period's budget into today's allowance according to its
/// `DailyBudgetMode`.
///
/// Every mode works off the same pool — the budget less the day-one lump (which
/// `PeriodKey.splitAmount` pays out separately) and less anything reserved for
/// upcoming charges — so the modes differ only in how that pool is spread.
enum DailyBudgetCalculator {

    static func breakdown(
        period: PeriodKey,
        reserved: Decimal = 0,
        spentByDay: [Date: Decimal] = [:],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> DailyBudgetBreakdown {
        let totalDays = max(1, period.daysInPeriod)
        let pool = period.totalBudget - period.carryOverAmount - reserved

        let periodStart = calendar.startOfDay(for: period.startDate)
        let today = calendar.startOfDay(for: referenceDate)
        let rawElapsed = calendar.dateComponents([.day], from: periodStart, to: today).day ?? 0
        // Clamp into the period: before it starts we're on day one, and after it
        // ends there are no further days to spread across.
        let daysElapsed = min(max(0, rawElapsed), totalDays - 1)

        let spentBeforeToday = spentByDay
            .filter { $0.key < today && $0.key >= periodStart }
            .values
            .reduce(Decimal.zero, +)

        switch period.dailyMode {
        case .STATIC:
            return DailyBudgetBreakdown(
                baseDaily: pool / Decimal(totalDays),
                carriedIn: 0, pendingSurplus: 0, undecidedDays: []
            )

        case .DYNAMIC:
            let remainingDays = max(1, totalDays - daysElapsed)
            return DailyBudgetBreakdown(
                baseDaily: (pool - spentBeforeToday) / Decimal(remainingDays),
                carriedIn: 0, pendingSurplus: 0, undecidedDays: []
            )

        case .CARRY_OVER:
            // Every past day's allowance is still on the table, minus whatever
            // has been spent out of it — overspending carries forward as debt.
            let base = pool / Decimal(totalDays)
            let earnedSoFar = base * Decimal(daysElapsed)
            return DailyBudgetBreakdown(
                baseDaily: base,
                carriedIn: earnedSoFar - spentBeforeToday,
                pendingSurplus: 0, undecidedDays: []
            )

        case .ASK_ME:
            return askMeBreakdown(
                period: period,
                pool: pool,
                totalDays: totalDays,
                daysElapsed: daysElapsed,
                periodStart: periodStart,
                spentByDay: spentByDay,
                calendar: calendar
            )
        }
    }

    /// Replays the period one day at a time, because each day's allowance
    /// depends on what the user decided about the days before it.
    private static func askMeBreakdown(
        period: PeriodKey,
        pool: Decimal,
        totalDays: Int,
        daysElapsed: Int,
        periodStart: Date,
        spentByDay: [Date: Decimal],
        calendar: Calendar
    ) -> DailyBudgetBreakdown {
        var base = pool / Decimal(totalDays)
        var pot: Decimal = 0
        var pending: Decimal = 0
        var undecided: [Date] = []

        for dayIndex in 0..<daysElapsed {
            guard let day = calendar.date(byAdding: .day, value: dayIndex, to: periodStart) else { continue }

            let allowance = base + pot
            pot = 0
            let surplus = allowance - (spentByDay[day] ?? 0)
            let daysLeftAfter = Decimal(max(1, totalDays - (dayIndex + 1)))

            if surplus < 0 {
                // Overspending is never the user's call — it always thins out
                // the days that are left.
                base += surplus / daysLeftAfter
            } else if surplus > 0 {
                switch period.surplusDecisions[PeriodKey.dayKey(day, calendar: calendar)] {
                case .spreadOverRemaining:
                    base += surplus / daysLeftAfter
                case .carryToToday:
                    pot += surplus
                case nil:
                    pending += surplus
                    undecided.append(day)
                }
            }
        }

        return DailyBudgetBreakdown(
            baseDaily: base,
            carriedIn: pot,
            pendingSurplus: pending,
            undecidedDays: undecided
        )
    }

    /// Applies one choice to every day still awaiting it, which is what the
    /// pill's two buttons offer.
    static func decisions(
        applying decision: DailySurplusDecision,
        to days: [Date],
        existing: [String: DailySurplusDecision],
        calendar: Calendar = .current
    ) -> [String: DailySurplusDecision] {
        var updated = existing
        for day in days {
            updated[PeriodKey.dayKey(day, calendar: calendar)] = decision
        }
        return updated
    }
}
