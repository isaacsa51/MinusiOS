//
//  CategoryEntity.swift
//  minus
//

import Foundation
import SwiftData

@Model
class CategoryEntity {
    @Attribute(.unique) var id: UUID
    /// Unique on purpose: the name is the identity the user works with, and the
    /// editor resolves what they typed by matching on it.
    @Attribute(.unique) var name: String
    var isHidden: Bool = false
    var usageCount: Int = 0
    var lastUsedAt: Date?
    var createdAt: Date
    /// Both limit columns are set together — a limit needs an amount and a
    /// unit, so either both are present or there is no limit.
    var limitAmount: Double?
    /// `CategoryLimitUnit` raw value.
    var limitUnit: String?

    init(
        id: UUID,
        name: String,
        isHidden: Bool = false,
        usageCount: Int = 0,
        lastUsedAt: Date? = nil,
        createdAt: Date,
        limitAmount: Double? = nil,
        limitUnit: String? = nil
    ) {
        self.id = id
        self.name = name
        self.isHidden = isHidden
        self.usageCount = usageCount
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
        self.limitAmount = limitAmount
        self.limitUnit = limitUnit
    }
}
