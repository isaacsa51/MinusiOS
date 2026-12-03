//
//  SchemaV1.swift
//  minus
//

import SwiftData

enum SchemaV1: VersionedSchema {
    /// 1.2.0 added the savings-pocket and recurring-occurrence models plus `isAdjustment` and
    /// `pocketExternalId` on `TransactionEntity`; 1.3.0 added `CategoryEntity`
    /// and `sourceTransactionId`. Additive only, so SwiftData migrates
    /// existing stores on its own.
    static var versionIdentifier = Schema.Version(1, 3, 0)

    static var models: [any PersistentModel.Type] {
        [
            TransactionEntity.self,
            PeriodEntity.self,
            CategoryEntity.self,
            SavingsPocketEntity.self,
            RecurrentOccurrenceEntity.self
        ]
    }
}
