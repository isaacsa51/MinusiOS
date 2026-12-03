//
//  RecurrentOccurrenceRepositoryImpl.swift
//  minus
//

import Foundation
import SwiftData

class RecurrentOccurrenceRepositoryImpl: RecurrentOccurrenceRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func getRecurrentOccurrences() async throws -> [RecurrentOccurrence] {
        let descriptor = FetchDescriptor<RecurrentOccurrenceEntity>(
            sortBy: [SortDescriptor(\.occurrenceDate)]
        )
        return try context.fetch(descriptor).map { Self.mapToDomain($0) }
    }

    func save(recurrentOccurrences: [RecurrentOccurrence]) async throws {
        guard !recurrentOccurrences.isEmpty else { return }

        // There are only ever a handful of these, so matching in memory beats
        // carrying a denormalized composite key on the model.
        var stored = try context.fetch(FetchDescriptor<RecurrentOccurrenceEntity>())

        for occurrence in recurrentOccurrences {
            let day = Calendar.current.startOfDay(for: occurrence.occurrenceDate)
            let match = stored.first {
                $0.transactionExternalId == occurrence.transactionExternalId
                    && $0.occurrenceDate == day
            }

            if let match {
                match.status = occurrence.status.rawValue
            } else {
                let entity = RecurrentOccurrenceEntity(
                    transactionExternalId: occurrence.transactionExternalId,
                    occurrenceDate: day,
                    status: occurrence.status.rawValue
                )
                context.insert(entity)
                stored.append(entity)
            }
        }

        try context.save()
    }

    private static func mapToDomain(_ entity: RecurrentOccurrenceEntity) -> RecurrentOccurrence {
        RecurrentOccurrence(
            transactionExternalId: entity.transactionExternalId,
            occurrenceDate: entity.occurrenceDate,
            status: RecurrentOccurrenceStatus(rawValue: entity.status) ?? .PAID
        )
    }
}
