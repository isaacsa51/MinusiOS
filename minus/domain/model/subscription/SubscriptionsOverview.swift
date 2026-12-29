//
//  SubscriptionsOverview.swift
//  minus
//

import Foundation

/// Where one occurrence of a recurring charge stands.
enum RecurrentChargeStatus {
    case paid
    case skipped
    /// Still ahead, and nothing has been recorded against it.
    case pending
}

/// One occurrence of a charge on one day, with where it stands.
struct SubscriptionCharge: Identifiable {
    var id: String { "\(transaction.id.uuidString)@\(date.timeIntervalSince1970)" }
    let transaction: Transaction
    let date: Date
    let status: RecurrentChargeStatus
}

/// A cycle and what it costs per month, for the breakdown.
struct FrequencyTotal: Identifiable {
    var id: RecurrentFrequency { frequency }
    let frequency: RecurrentFrequency
    let amount: Decimal
}

/// A charge's next unresolved occurrence.
struct UpcomingCharge: Identifiable {
    var id: UUID { transaction.id }
    let transaction: Transaction
    let nextChargeDate: Date
    /// Whether that date still falls inside the active budget period.
    let isInCurrentPeriod: Bool
}

/// Everything the subscriptions screen shows, computed in one pass.
struct SubscriptionsOverview {
    let activeCount: Int
    /// Every category with a running charge, oldest charge first, so each
    /// keeps its place — and its colour — as new ones are added.
    let categoryNames: [String]
    /// Every charge normalized to what it costs in a month, so cycles of
    /// different lengths add up to one commitment figure.
    let monthlyTotal: Decimal
    let monthlyTotalByFrequency: [RecurrentFrequency: Decimal]
    /// Due today, plus everything falling due within the next week.
    let dueSoon: [UpcomingCharge]
    /// The next occurrence of everything else.
    let upcoming: [UpcomingCharge]
    let daysUntilNextCharge: Int?
    /// The active period, or the current month while the budget is open.
    let periodStart: Date
    let periodEnd: Date
    let isOpenPeriod: Bool
    /// Keyed by the start of each day, for the calendar.
    let chargesByDay: [Date: [SubscriptionCharge]]
    let periodBudgetTotal: Decimal
    /// What the charges falling in this period add up to.
    let periodCommittedTotal: Decimal
    let currency: String

    var isEmpty: Bool { activeCount == 0 }

    /// How many different expenses fall in the period, however often each.
    var plannedInPeriodCount: Int {
        Set(chargesByDay.values.joined().map(\.transaction.id)).count
    }

    static func empty(periodStart: Date = Date(), periodEnd: Date = Date()) -> SubscriptionsOverview {
        SubscriptionsOverview(
            activeCount: 0,
            categoryNames: [],
            monthlyTotal: 0,
            monthlyTotalByFrequency: [:],
            dueSoon: [],
            upcoming: [],
            daysUntilNextCharge: nil,
            periodStart: periodStart,
            periodEnd: periodEnd,
            isOpenPeriod: false,
            chargesByDay: [:],
            periodBudgetTotal: 0,
            periodCommittedTotal: 0,
            currency: "USD"
        )
    }
}
