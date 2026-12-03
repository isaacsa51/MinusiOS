//
//  RecurrentOccurrenceEntity.swift
//  minus
//

import Foundation
import SwiftData

@Model
class RecurrentOccurrenceEntity {
    /// `clientGeneratedId` of the recurring transaction this occurrence belongs
    /// to. Not unique on its own — one charge has many occurrences.
    var transactionExternalId: String
    /// Normalized to the start of the day: Android keys occurrences by date,
    /// not by instant.
    var occurrenceDate: Date
    /// `RecurrentOccurrenceStatus` raw value.
    var status: String

    init(transactionExternalId: String, occurrenceDate: Date, status: String) {
        self.transactionExternalId = transactionExternalId
        self.occurrenceDate = occurrenceDate
        self.status = status
    }
}
