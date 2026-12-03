//
//  TransactionEntity.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 09/05/26.
//

import Foundation
import SwiftData

@Model
class TransactionEntity {
   // @attribute(.unique) it's the equal to @PrimaryKey on Room
    @Attribute(.unique) var id: UUID
    var amount: Double
    var createdAt: Date
    var clientGeneratedId: String
    var periodId: UUID
    var isDeleted: Bool
    @Attribute(originalName: "isCredit") var isIncome: Bool
    var isCreditCardCharge: Bool = false
    var isCreditCardPaid: Bool = false
    var categoryId: UUID
    var categoryName: String?
    var recurrentFrequency: String?
    var recurrentEndDate: Date?
    var subscriptionDay: Int?
    var extraNote: String?
    /// Android's `is_adjustment`: the user typed a leading `+` or `-`, so this
    /// moves the budget rather than recording a purchase.
    var isAdjustment: Bool = false
    /// Android's `pocket_id`. iOS has no pockets screen, so this is carried
    /// only to survive a CSV round trip.
    var pocketExternalId: String?
    /// The recurring template this row was materialized from, when it was.
    /// Never travels in the CSV — see `Transaction.sourceTransactionId`.
    var sourceTransactionId: UUID?

    init(
        id: UUID,
        amount: Double,
        createdAt: Date,
        clientGeneratedId: String,
        periodId: UUID,
        isDeleted: Bool,
        isIncome: Bool,
        isCreditCardCharge: Bool = false,
        isCreditCardPaid: Bool = false,
        categoryId: UUID,
        categoryName: String? = nil,
        recurrentFrequency: String? = nil,
        recurrentEndDate: Date? = nil,
        subscriptionDay: Int? = nil,
        extraNote: String? = nil,
        isAdjustment: Bool = false,
        pocketExternalId: String? = nil,
        sourceTransactionId: UUID? = nil
    ) {
        self.id = id
        self.amount = amount
        self.createdAt = createdAt
        self.clientGeneratedId = clientGeneratedId
        self.periodId = periodId
        self.isDeleted = isDeleted
        self.isIncome = isIncome
        self.isCreditCardCharge = isCreditCardCharge
        self.isCreditCardPaid = isCreditCardPaid
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.recurrentFrequency = recurrentFrequency
        self.recurrentEndDate = recurrentEndDate
        self.subscriptionDay = subscriptionDay
        self.extraNote = extraNote
        self.isAdjustment = isAdjustment
        self.pocketExternalId = pocketExternalId
        self.sourceTransactionId = sourceTransactionId
    }
}
