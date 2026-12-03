//
//  Category.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import Foundation

/// A spending category the user has actually used. Categories are stored rows
/// rather than something derived from the transactions on screen, so they can
/// carry a usage count, a hidden flag and a spending limit of their own.
struct Category: Identifiable, Equatable {
    let id: UUID
    let name: String
    /// Hidden categories stay on their old transactions but are not offered in
    /// the editor. Typing one again unhides it.
    var isHidden: Bool = false
    /// How many transactions have landed on this category — the editor orders
    /// its suggestions by this, most used first.
    var usageCount: Int = 0
    var lastUsedAt: Date?
    let createdAt: Date
    /// A spending cap, when the user set one.
    var limit: CategoryLimit? = nil
}

/// A cap on what a single category may take out of a window.
struct CategoryLimit: Equatable {
    let amount: Decimal
    let unit: CategoryLimitUnit
}

enum CategoryLimitUnit: String, CaseIterable {
    /// The current calendar week, starting on the locale's first weekday.
    case WEEKLY
    /// The whole active budget period.
    case PERIOD

    /// An unrecognized or missing unit falls back to `PERIOD`, matching Android.
    static func from(_ rawValue: String?) -> CategoryLimitUnit {
        rawValue.flatMap(CategoryLimitUnit.init(rawValue:)) ?? .PERIOD
    }
}
