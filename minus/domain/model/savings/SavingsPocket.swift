//
//  SavingsPocket.swift
//  minus
//

import Foundation

/// A savings pocket the user created in the Android app. iOS has no pockets
/// screen yet, so this type only exists to survive a CSV round trip — see
/// `SavingsPocketRepository`.
struct SavingsPocket: Identifiable, Equatable {
    /// The CSV's `pocket_id`, and the only identity the two apps share.
    /// Transactions point at a pocket through this value.
    let id: String
    let name: String
    let target: Decimal?
    let targetDate: Date?
    let createdAt: Date

    /// A nameless pocket is the single "goal" pocket that drives the savings
    /// card, rather than one of the user's named ones.
    var isGoalPocket: Bool { name.isEmpty }

    /// What to call it on screen: the goal pocket has no name of its own, and
    /// the blank it would otherwise show says nothing.
    var displayName: String {
        isGoalPocket ? String(localized: "Savings goal") : name
    }
}
