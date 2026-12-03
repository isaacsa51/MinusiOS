//
//  RecurrentOccurrenceRepository.swift
//  minus
//

import Foundation

/// Occurrences of recurring charges the user has already resolved — paid, or
/// deliberately skipped. A recurring charge stops counting against the budget
/// once its occurrence is recorded here.
protocol RecurrentOccurrenceRepository {
    /// Every resolved occurrence, oldest first. Callers index it by
    /// transaction and day, the pair that identifies an occurrence.
    func getRecurrentOccurrences() async throws -> [RecurrentOccurrence]

    /// Upserts by transaction and occurrence day, so recording the same
    /// occurrence again flips its status in place rather than adding a second
    /// row.
    func save(recurrentOccurrences: [RecurrentOccurrence]) async throws
}

extension RecurrentOccurrenceRepository {
    /// Records one occurrence. `transactionExternalId` is the recurring
    /// template's `clientGeneratedId` — resolve it from
    /// `sourceTransactionId ?? id` so a materialized copy never records itself
    /// in place of the template.
    func resolve(
        transactionExternalId: String,
        occurrenceDate: Date,
        as status: RecurrentOccurrenceStatus
    ) async throws {
        try await save(recurrentOccurrences: [
            RecurrentOccurrence(
                transactionExternalId: transactionExternalId,
                occurrenceDate: occurrenceDate,
                status: status
            )
        ])
    }
}
