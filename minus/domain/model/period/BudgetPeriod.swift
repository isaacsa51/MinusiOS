//
//  BudgetPeriod.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import Foundation

enum BudgetPeriod: String, CaseIterable {
    case daily, weekly, biweekly, monthly
    /// A budget with no end date. It takes a total and a start date and keeps
    /// running: its horizon rolls forward with today, the daily split is always
    /// `DYNAMIC`, and the history groups by calendar month instead of by
    /// period.
    case open

    /// The windows the budget pill can show. `open` is not one of them — it is
    /// the shape of the budget, not a window, and an open budget shows its
    /// whole balance rather than letting the user pick.
    static var pillWindows: [BudgetPeriod] { allCases.filter { $0 != .open } }

    /// The windows a period of `days` can actually split into. A window longer
    /// than the period itself is clamped to the period by
    /// `PeriodKey.windowDays(for:)`, so offering it would show the same number
    /// twice under two different names — a seven-day budget has no fortnight
    /// and no month. Thresholds match Android's `availablePeriodsFor`.
    static func windows(forDays days: Int) -> [BudgetPeriod] {
        var windows: [BudgetPeriod] = [.daily]
        if days >= 7 { windows.append(.weekly) }
        if days >= 14 { windows.append(.biweekly) }
        if days >= 30 { windows.append(.monthly) }
        return windows
    }
}

/// What happens to money left over when a period *ends*.
enum RemainingBudgetStrategy: String, CaseIterable {
    case ASK_ALWAYS, SPLIT_EQUALLY, ADD_TO_FIRST_DAY
}

/// How the daily amount is derived from the period's budget — a separate axis
/// from `RemainingBudgetStrategy`, which only governs period boundaries.
///
/// Raw values are the wire format of the Android app's `split_mode` CSV column,
/// so the two stay interchangeable without a mapping table.
enum DailyBudgetMode: String, CaseIterable, Identifiable {
    /// Remaining budget ÷ remaining days, recomputed every day.
    case DYNAMIC
    /// Unspent days pile onto the next day and keep accumulating.
    case CARRY_OVER
    /// The user decides each day what happens to the previous days' surplus.
    case ASK_ME
    /// Total ÷ total days, fixed for the whole period.
    case STATIC

    var id: String { rawValue }
}

/// What the user chose to do with an unused day's budget under `ASK_ME`.
enum DailySurplusDecision: String {
    case spreadOverRemaining = "SPREAD"
    case carryToToday = "CARRY"
}

struct BudgetSettings {
    var totalBudget: Decimal
    var period: BudgetPeriod
    var startDate: Date
    var endDate: Date? = nil
    var currency: String = "USD"
    var daysInPeriod: Int = 1
    var rollOverEnabled: Bool = false
    var rollOverLimit: Decimal? = nil
    var rollOverCarryForward: Bool = false
    var remainingBudgetStrategy: RemainingBudgetStrategy = .ASK_ALWAYS
    var dailyBudgetMode: DailyBudgetMode = .DYNAMIC
    var creditCardCutOff: Int? = nil

    /// An open budget never splits by a fixed window, so it ignores whatever
    /// daily mode is stored and always spreads what is left over the days that
    /// remain.
    var effectiveDailyBudgetMode: DailyBudgetMode {
        period == .open ? .DYNAMIC : dailyBudgetMode
    }

    /// An open budget is complete without an end date; every other kind needs
    /// one before it can be used.
    var isConfigured: Bool {
        period == .open || endDate != nil
    }

    func getDaysForPeriod() -> Int {
        // An explicit end date is the authority: the user picked that window,
        // so it must not be rounded up to the period type's nominal length —
        // otherwise `daysInPeriod` and `endDate` describe different periods.
        if let endDate {
            let calendar = Calendar.current
            let days = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: startDate),
                to: calendar.startOfDay(for: endDate)
            ).day ?? 0
            return Swift.max(1, days + 1)
        }

        let baseDays: Int
        
        switch period {
            case .daily: baseDays = 1
            case .weekly: baseDays = 7
            case .biweekly: baseDays = 14
            case .monthly: baseDays = 30
            // An open budget that hasn't run a day yet is one day long; the
            // branch above takes over as soon as its horizon has moved.
            case .open: baseDays = 1
        }
        
        return Swift.max(baseDays, daysInPeriod)
    }
    
    func calculateDailyBudget() -> Decimal {
        let days = getDaysForPeriod()
        
        if days > 0 {
            let result = totalBudget / Decimal(days)
            var roundedResult = Decimal()
            var mutableResult = result
            
            NSDecimalRound(&roundedResult, &mutableResult, 2, .plain)
            return roundedResult
        } else {
            return totalBudget
        }
    }
    
    func getPeriodEndDate(today: Date = Date()) -> Date {
        // An open budget has not ended, so its horizon is today at the
        // earliest; a stored end date only ever pushes it further out.
        if period == .open {
            return Swift.max(endDate ?? today, today)
        }

        if let endDate = endDate {
            return endDate
        }

        let daysToAdd = getDaysForPeriod() - 1

        return Calendar.current.date(byAdding: .day, value: daysToAdd, to: startDate) ?? startDate
    }
    
    static let `default` = BudgetSettings(
        totalBudget: .zero,
        period: .daily,
        startDate: Date()
    )
}
