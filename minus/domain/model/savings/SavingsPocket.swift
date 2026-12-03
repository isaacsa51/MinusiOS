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

    /// Android treats a nameless pocket as the single "goal" pocket that drives
    /// the savings card, rather than one of the user's named ones.
    var isGoalPocket: Bool { name.isEmpty }
}
