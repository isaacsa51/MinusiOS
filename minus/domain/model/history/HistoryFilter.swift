//
//  HistoryFilter.swift
//  minus
//

import Foundation

/// A bound on the amount, as typed in the search box (`>100`) or set in the
/// filter sheet.
struct AmountBound: Equatable {
    enum Comparison: String, Equatable {
        case greaterThan = ">"
        case greaterOrEqual = ">="
        case lessThan = "<"
        case lessOrEqual = "<="
        case equal = "="
    }

    let comparison: Comparison
    let value: Decimal

    func matches(_ amount: Decimal) -> Bool {
        switch comparison {
        case .greaterThan: return amount > value
        case .greaterOrEqual: return amount >= value
        case .lessThan: return amount < value
        case .lessOrEqual: return amount <= value
        case .equal: return amount == value
        }
    }
}

/// The kinds of row the sheet can narrow to. Separate from the text search,
/// which can't express them.
enum TransactionKind: String, CaseIterable, Identifiable {
    case expense
    case income
    case recurring

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .expense: return String(localized: "Expenses")
        case .income: return String(localized: "Income")
        case .recurring: return String(localized: "Recurring")
        }
    }

    func matches(_ transaction: Transaction) -> Bool {
        switch self {
        case .expense: return !transaction.isIncome && transaction.recurrentFrequency == nil
        case .income: return transaction.isIncome
        case .recurring: return transaction.recurrentFrequency != nil
        }
    }
}

/// What the history is currently showing.
///
/// The search box fills `terms`, `amount` and `day`; the filter sheet fills
/// `dateRange`, `kinds` and `categories`. Both end up here so the list has one
/// thing to consult rather than two.
struct HistoryFilter: Equatable {
    var terms: [String] = []
    var amount: AmountBound?
    /// A single day typed into the search box.
    var day: Date?
    /// A span picked in the sheet.
    var dateRange: ClosedRange<Date>?
    var kinds: Set<TransactionKind> = []
    var categories: Set<String> = []

    var isEmpty: Bool {
        terms.isEmpty && amount == nil && day == nil
            && dateRange == nil && kinds.isEmpty && categories.isEmpty
    }

    /// How many narrowing choices are active, for the badge on the filter
    /// button. The text box doesn't count — it's visible on screen already.
    var activeFilterCount: Int {
        (dateRange == nil ? 0 : 1) + (kinds.isEmpty ? 0 : 1) + (categories.isEmpty ? 0 : 1)
    }

    func matches(_ transaction: Transaction, calendar: Calendar = .current) -> Bool {
        if let amount, !amount.matches(transaction.amount) { return false }

        if let day,
           !calendar.isDate(transaction.createdAt, inSameDayAs: day) { return false }

        if let dateRange {
            let day = calendar.startOfDay(for: transaction.createdAt)
            guard dateRange.contains(day) else { return false }
        }

        // Any of the chosen kinds will do: picking expenses and income means
        // both, not neither.
        if !kinds.isEmpty, !kinds.contains(where: { $0.matches(transaction) }) { return false }

        if !categories.isEmpty {
            guard let name = transaction.categoryName, categories.contains(name) else { return false }
        }

        // Every term has to appear somewhere — narrowing as you type is the
        // point.
        return terms.allSatisfy { term in Self.haystack(for: transaction).contains(term) }
    }

    /// Category and note, folded so that accents and case don't get in the way
    /// of finding "cafe" when it was typed "café".
    private static func haystack(for transaction: Transaction) -> String {
        [transaction.categoryName, transaction.extraNote]
            .compactMap { $0 }
            .joined(separator: " ")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }
}
