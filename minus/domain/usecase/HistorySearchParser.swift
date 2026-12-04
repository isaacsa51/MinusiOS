//
//  HistorySearchParser.swift
//  minus
//

import Foundation

/// Turns what the user typed into the search box into a filter.
///
/// Deliberately smaller than Android's, which parses partial dates, month
/// names and locale-specific numeric orders across four hundred lines. This
/// handles the three things worth having on day one — free text, an amount
/// comparison and a date — and leaves the rest as text, which still finds
/// things rather than failing.
enum HistorySearchParser {
    static func parse(
        _ query: String,
        locale: Locale = .current,
        calendar: Calendar = .current
    ) -> HistoryFilter {
        var filter = HistoryFilter()
        var terms: [String] = []

        for token in tokenize(query) {
            if let amount = amountBound(from: token) {
                // The last one wins: retyping a bound replaces it rather than
                // producing a query that can't match anything.
                filter.amount = amount
            } else if let day = date(from: token, locale: locale, calendar: calendar) {
                filter.day = day
            } else {
                terms.append(
                    token.folding(
                        options: [.diacriticInsensitive, .caseInsensitive], locale: locale
                    )
                )
            }
        }

        filter.terms = terms.filter { !$0.isEmpty }
        return filter
    }

    /// Splits on spaces, but keeps a quoted run together so a category with a
    /// space in it can be searched as one thing.
    static func tokenize(_ query: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false

        for character in query {
            if character == "\"" {
                inQuotes.toggle()
                continue
            }
            if character.isWhitespace && !inQuotes {
                if !current.isEmpty { tokens.append(current) }
                current = ""
                continue
            }
            current.append(character)
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// `>100`, `>=100`, `<50`, `<=50`, `=12.5`. A bare number stays text: it
    /// is far more often part of a note than a comparison.
    static func amountBound(from token: String) -> AmountBound? {
        let comparisons: [AmountBound.Comparison] = [
            .greaterOrEqual, .lessOrEqual, .greaterThan, .lessThan, .equal
        ]

        for comparison in comparisons where token.hasPrefix(comparison.rawValue) {
            let rest = String(token.dropFirst(comparison.rawValue.count))
                .replacingOccurrences(of: ",", with: "")
            guard !rest.isEmpty, let value = Decimal(string: rest) else { return nil }
            return AmountBound(comparison: comparison, value: value)
        }
        return nil
    }

    /// A date written the way this locale writes dates. Partial dates and
    /// month names are not handled; they fall through to text.
    static func date(from token: String, locale: Locale, calendar: Calendar) -> Date? {
        // A token with no digits can't be a date, and trying the formatter on
        // every word is both slow and prone to odd matches.
        guard token.contains(where: \.isNumber) else { return nil }

        for style in [DateFormatter.Style.short, .medium] {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.dateStyle = style
            formatter.timeStyle = .none
            if let date = formatter.date(from: token) {
                return calendar.startOfDay(for: date)
            }
        }
        return nil
    }
}
