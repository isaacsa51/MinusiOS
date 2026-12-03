//
//  InMemoryRecurrentOccurrenceRepository.swift
//  minusTests
//

import Foundation
@testable import minus

final class InMemoryRecurrentOccurrenceRepository: RecurrentOccurrenceRepository {
    private var occurrences: [RecurrentOccurrence] = []

    func getRecurrentOccurrences() async throws -> [RecurrentOccurrence] {
        occurrences.sorted { $0.occurrenceDate < $1.occurrenceDate }
    }

    func save(recurrentOccurrences: [RecurrentOccurrence]) async throws {
        for occurrence in recurrentOccurrences {
            let day = Calendar.current.startOfDay(for: occurrence.occurrenceDate)
            let normalized = RecurrentOccurrence(
                transactionExternalId: occurrence.transactionExternalId,
                occurrenceDate: day,
                status: occurrence.status
            )
            // Identity is the transaction plus the day, never the status, so a
            // re-record flips PAID to SKIPPED in place.
            if let index = occurrences.firstIndex(where: {
                $0.transactionExternalId == normalized.transactionExternalId
                    && $0.occurrenceDate == day
            }) {
                occurrences[index] = normalized
            } else {
                occurrences.append(normalized)
            }
        }
    }
}
