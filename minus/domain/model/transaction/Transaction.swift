//
//  Transaction.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import Foundation

struct Transaction: Identifiable {
    let id: UUID
    let amount: Decimal
    let createdAt: Date
    let clientGeneratedId: String
    let periodId: UUID
    var isDeleted: Bool = false
    var isRecurrent: Bool { recurrentFrequency != nil }
    var recurrentFrequency: RecurrentFrequency?
    var recurrentEndDate: Date?
    var subscriptionDay: Int?
    let categoryId: UUID
    let categoryName: String?
    var isIncome: Bool = false
    var isCreditCardCharge: Bool = false
    var isCreditCardPaid: Bool = false
    /// Free-text note, shown only while the transaction-notes setting is on.
    /// Normalized to nil when blank.
    var extraNote: String? = nil
    /// True when the amount moves the budget instead of recording a purchase —
    /// an income or a decrease. The CSV calls it `is_adjustment`, and Android
    /// leaves these out of its spending analytics.
    var isAdjustment: Bool = false
    /// The savings pocket this contributes to, as the CSV's `pocket_id`. iOS
    /// has no pockets screen; the value is kept so a round trip preserves it.
    var pocketExternalId: String? = nil
    /// When this row was materialized from a recurring template — by marking an
    /// occurrence paid — the template it came from. Resolving an occurrence
    /// always works on `sourceTransactionId ?? id`, so a copy never records
    /// itself instead of the original.
    ///
    /// Local only: Android has the same field and likewise keeps it out of the
    /// CSV, so the link is rebuilt per device rather than shared.
    var sourceTransactionId: UUID? = nil
}

enum RecurrentFrequency: String, CaseIterable {
    /// A single charge scheduled for a future date rather than a repeating one.
    /// Android offers it in its own frequency picker, so it travels in the CSV
    /// and iOS has to understand it.
    case ONCE
    case WEEKLY, BIWEEKLY, MONTHLY
    /// Not offered in the picker, and Android has no equivalent — an export
    /// carrying one is discarded on that side. Kept so a row written by an
    /// older build still decodes instead of silently losing its recurrence.
    case DAILY
}

extension RecurrentFrequency {
    var displayName: String {
        switch self {
        case .ONCE: return String(localized: "Once")
        case .DAILY: return String(localized: "Daily")
        case .WEEKLY: return String(localized: "Weekly")
        case .BIWEEKLY: return String(localized: "Biweekly")
        case .MONTHLY: return String(localized: "Monthly")
        }
    }
}
