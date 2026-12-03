//
//  RecurrentOccurrence.swift
//  minus
//

import Foundation

/// One occurrence of a recurring charge the user has already resolved — paid,
/// or deliberately skipped. Android records these so a recurring charge stops
/// counting against the budget once it has been dealt with; iOS only stores
/// them so a CSV round trip doesn't drop them.
struct RecurrentOccurrence: Hashable {
    /// `clientGeneratedId` of the recurring transaction — the id the CSV
    /// carries for it.
    let transactionExternalId: String
    let occurrenceDate: Date
    let status: RecurrentOccurrenceStatus
}

enum RecurrentOccurrenceStatus: String, CaseIterable {
    case PAID, SKIPPED
}
