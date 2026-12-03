//
//  SavingsPocketEntity.swift
//  minus
//

import Foundation
import SwiftData

@Model
class SavingsPocketEntity {
    /// The CSV's `pocket_id`. Pockets only ever originate in the Android app,
    /// so this shared id is the whole identity.
    @Attribute(.unique) var externalId: String
    var name: String
    var target: Double?
    var targetDate: Date?
    var createdAt: Date

    init(
        externalId: String,
        name: String,
        target: Double? = nil,
        targetDate: Date? = nil,
        createdAt: Date
    ) {
        self.externalId = externalId
        self.name = name
        self.target = target
        self.targetDate = targetDate
        self.createdAt = createdAt
    }
}
