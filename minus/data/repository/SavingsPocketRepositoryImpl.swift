//
//  SavingsPocketRepositoryImpl.swift
//  minus
//

import Foundation
import SwiftData

class SavingsPocketRepositoryImpl: SavingsPocketRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func getSavingsPockets() async throws -> [SavingsPocket] {
        let descriptor = FetchDescriptor<SavingsPocketEntity>(
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor).map { Self.mapToDomain($0) }
    }

    func save(savingsPockets: [SavingsPocket]) async throws {
        guard !savingsPockets.isEmpty else { return }

        var byExternalId = Dictionary(
            try context.fetch(FetchDescriptor<SavingsPocketEntity>())
                .map { ($0.externalId, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for pocket in savingsPockets {
            if let entity = byExternalId[pocket.id] {
                entity.name = pocket.name
                entity.target = pocket.target.map(Self.double)
                entity.targetDate = pocket.targetDate
                entity.createdAt = pocket.createdAt
            } else {
                let entity = SavingsPocketEntity(
                    externalId: pocket.id,
                    name: pocket.name,
                    target: pocket.target.map(Self.double),
                    targetDate: pocket.targetDate,
                    createdAt: pocket.createdAt
                )
                context.insert(entity)
                byExternalId[pocket.id] = entity
            }
        }

        try context.save()
    }

    private static func mapToDomain(_ entity: SavingsPocketEntity) -> SavingsPocket {
        SavingsPocket(
            id: entity.externalId,
            name: entity.name,
            target: entity.target.map { Decimal($0) },
            targetDate: entity.targetDate,
            createdAt: entity.createdAt
        )
    }

    private static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}
