//
//  CategorySuggestionRanker.swift
//  minus
//

import Foundation

/// Orders the category chips by how likely each one is to be what the user is
/// about to pick: "at this hour, for about this much, you usually spend on X".
///
/// Two weak signals, deliberately: the hour of day and how close the amount is
/// to what that category normally costs. Neither is reliable alone, and
/// together they only reorder a list the user can still scroll — so being
/// wrong costs nothing.
enum CategorySuggestionRanker {
    /// How far from the current hour still counts as "around now", wrapping
    /// around midnight.
    private static let hourWindow = 2
    private static let hoursInDay = 24
    /// Within a fifth of the typed amount is a strong match.
    private static let closeAmountRatio = Decimal(string: "1.2") ?? 1
    /// Within half again is a weak one.
    private static let nearAmountRatio = Decimal(string: "1.5") ?? 1

    static func rank(
        _ categories: [Category],
        history: [Transaction],
        typedAmount: Decimal?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Category] {
        let known = Set(categories.map(\.name))
        guard !known.isEmpty else { return categories }

        let currentHour = calendar.component(.hour, from: now)
        var scores: [String: Int] = [:]

        for transaction in history {
            // The same exclusions as everywhere else: an adjustment buys
            // nothing and a recurring charge isn't typed by hand.
            guard !transaction.isDeleted, !transaction.isAdjustment,
                  !transaction.isRecurrent, !transaction.isIncome,
                  transaction.amount > 0,
                  let name = transaction.categoryName, known.contains(name)
            else { continue }

            let score = hourScore(
                calendar.component(.hour, from: transaction.createdAt), currentHour
            ) + amountScore(past: transaction.amount, typed: typedAmount)

            if score > 0 { scores[name, default: 0] += score }
        }

        guard !scores.isEmpty else { return categories }

        // A stable sort: categories that scored the same keep the order they
        // already had, which is most-used first.
        return categories.enumerated()
            .sorted { left, right in
                let leftScore = scores[left.element.name] ?? 0
                let rightScore = scores[right.element.name] ?? 0
                return leftScore == rightScore
                    ? left.offset < right.offset
                    : leftScore > rightScore
            }
            .map(\.element)
    }

    private static func hourScore(_ past: Int, _ current: Int) -> Int {
        let difference = abs(past - current)
        return min(difference, hoursInDay - difference) <= hourWindow ? 1 : 0
    }

    private static func amountScore(past: Decimal, typed: Decimal?) -> Int {
        guard let typed, typed > 0, past > 0 else { return 0 }

        let ratio = max(past, typed) / min(past, typed)
        if ratio <= closeAmountRatio { return 2 }
        if ratio <= nearAmountRatio { return 1 }
        return 0
    }
}
