//
//  SavingsPocketCalculator.swift
//  minus
//

import Foundation

/// A pocket and what is currently in it.
struct SavingsPocketStatus: Identifiable {
    var id: String { pocket.id }
    let pocket: SavingsPocket
    let balance: Decimal

    /// How close the pocket is to its target, 0...1. Nil when it has no
    /// target to measure against.
    var progress: Double? {
        guard let target = pocket.target, target > 0 else { return nil }
        let ratio = NSDecimalNumber(decimal: balance / target).doubleValue
        return min(max(ratio, 0), 1)
    }
}

/// What moved in and out of pockets over some stretch of time.
struct PocketFlow: Equatable {
    let added: Decimal
    let withdrawn: Decimal
}

/// The arithmetic behind savings pockets.
///
/// A pocket entry is an adjustment, not spending: putting money aside moves it
/// out of what's spendable without buying anything, and taking it back is the
/// reverse. On the wire a deposit is a positive amount and a withdrawal a
/// negative one, which this app stores as a magnitude plus `isIncome` — so
/// every signed figure below has to be read back through that flag.
enum SavingsPocketCalculator {
    /// The signed value of a pocket entry: positive went in, negative came
    /// back out.
    static func signedAmount(of transaction: Transaction) -> Decimal {
        transaction.isIncome ? -transaction.amount : transaction.amount
    }

    static func entries(in transactions: [Transaction]) -> [Transaction] {
        transactions.filter { $0.pocketExternalId != nil && !$0.isDeleted }
    }

    /// What each pocket holds, keyed by the pocket's shared id.
    static func balances(in transactions: [Transaction]) -> [String: Decimal] {
        var balances: [String: Decimal] = [:]
        for entry in entries(in: transactions) {
            guard let pocketId = entry.pocketExternalId else { continue }
            balances[pocketId, default: 0] += signedAmount(of: entry)
        }
        return balances
    }

    static func statuses(
        of pockets: [SavingsPocket],
        in transactions: [Transaction]
    ) -> [SavingsPocketStatus] {
        let balances = balances(in: transactions)
        return pockets.map { SavingsPocketStatus(pocket: $0, balance: balances[$0.id] ?? 0) }
    }

    /// What went in and what came back out. Nil when nothing moved at all,
    /// so the card can stay off screen rather than showing two zeroes.
    static func flow(in transactions: [Transaction]) -> PocketFlow? {
        let rows = entries(in: transactions)
        guard !rows.isEmpty else { return nil }

        var added = Decimal.zero
        var withdrawn = Decimal.zero
        for row in rows {
            let amount = signedAmount(of: row)
            if amount > 0 {
                added += amount
            } else {
                withdrawn += -amount
            }
        }
        return PocketFlow(added: added, withdrawn: withdrawn)
    }

    /// The single nameless pocket that tracks the savings goal, reconciled
    /// against the preferences.
    ///
    /// Returns nil when nothing needs saving — either there is no goal and no
    /// pocket, or the pocket already matches. Keeping the existing deadline
    /// when neither the target nor the horizon moved is what stops the date
    /// from creeping forward every time the screen is opened.
    static func goalPocketUpdate(
        existing: SavingsPocket?,
        previous: SavingsPreferences?,
        updated: SavingsPreferences,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> SavingsPocket? {
        let target = updated.savingsGoalAmount.flatMap { $0 > 0 ? $0 : nil }
        let deadline: Date? = target == nil
            ? nil
            : updated.savingsGoalMonths
                .flatMap { $0 > 0 ? $0 : nil }
                .flatMap { calendar.date(byAdding: .month, value: $0, to: today) }

        guard let existing else {
            guard let target else { return nil }
            return SavingsPocket(
                id: newPocketId(at: today),
                name: "",
                target: target,
                targetDate: deadline,
                createdAt: today
            )
        }

        let targetMatches = existing.target == target
        let monthsChanged = previous != nil && previous?.savingsGoalMonths != updated.savingsGoalMonths
        let keepsDeadline = targetMatches && !monthsChanged
            && existing.targetDate != nil && deadline != nil

        let reconciled = SavingsPocket(
            id: existing.id,
            name: existing.name,
            target: targetMatches ? existing.target : target,
            targetDate: keepsDeadline ? existing.targetDate : deadline,
            createdAt: existing.createdAt
        )
        return reconciled == existing ? nil : reconciled
    }

    /// Pocket ids are shared with the Android app through the CSV, where they
    /// are read as a number — a UUID would be dropped on import. Epoch
    /// milliseconds is what Android itself hands out.
    static func newPocketId(at date: Date = Date()) -> String {
        String(Int64((date.timeIntervalSince1970 * 1000).rounded()))
    }
}
