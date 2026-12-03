//
//  SplitExpenseCalculator.swift
//  minus
//

import Foundation

/// One part of an expense that was split across categories.
struct ExpenseSplit: Equatable, Identifiable {
    var id: String { "\(category)-\(amount)" }
    let category: String
    let amount: Decimal
}

/// A part as it looks while still being typed: either side may be missing.
struct SplitPreviewPart: Identifiable {
    let id: Int
    let category: String?
    let amount: Decimal?
}

enum SplitOutcome: Equatable {
    /// Not a split at all — save it as one ordinary expense.
    case notSplit
    /// A term doesn't evaluate to money.
    case invalidAmount
    /// Different numbers of amounts and categories, so there's no telling
    /// which belongs to which.
    case mismatch(amounts: Int, categories: Int)
    case split([ExpenseSplit])
}

/// Splitting one amount across several categories: `80+20` against
/// `comida+taxi` books 80 to comida and 20 to taxi.
///
/// The category field decides, not the amount. `+` is normally arithmetic on
/// the numpad, and it stays arithmetic — unless the category text names more
/// than one category, in which case the pluses on both sides line up with each
/// other.
enum SplitExpenseCalculator {
    /// The categories named in the field, in order.
    static func categories(in text: String) -> [String] {
        text.split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func amountTerms(in input: String) -> [String] {
        input.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "+")
    }

    /// A leading `+` or `-` makes the amount an income or a decrease, which is
    /// never a split.
    static func isSignedInput(_ input: String) -> Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("+") || trimmed.hasPrefix("-")
    }

    /// - Parameters:
    ///   - isExistingCategory: a category the user already has can legitimately
    ///     contain a `+` in its name, and then it isn't a split.
    ///   - evaluateTerm: how to read one term, so the caller's own expression
    ///     evaluator is used rather than a second implementation.
    static func outcome(
        input: String,
        categoryText: String,
        isExistingCategory: (String) -> Bool = { _ in false },
        evaluateTerm: (String) -> Decimal? = { Decimal(string: $0.trimmingCharacters(in: .whitespaces)) }
    ) -> SplitOutcome {
        guard categoryText.contains("+"), !isExistingCategory(categoryText) else { return .notSplit }

        let categories = categories(in: categoryText)
        guard categories.count >= 2, !isSignedInput(input) else { return .notSplit }

        let terms = amountTerms(in: input)
        guard terms.count == categories.count else {
            return .mismatch(amounts: terms.count, categories: categories.count)
        }

        var parts: [ExpenseSplit] = []
        for (category, term) in zip(categories, terms) {
            guard let amount = evaluateTerm(term), amount > 0 else { return .invalidAmount }
            parts.append(ExpenseSplit(category: category, amount: amount))
        }
        return .split(parts)
    }

    /// What to show while it's being typed: as many rows as the longer of the
    /// two sides, so a missing amount or category reads as a gap.
    static func preview(
        input: String,
        categoryText: String,
        evaluateTerm: (String) -> Decimal? = { Decimal(string: $0.trimmingCharacters(in: .whitespaces)) }
    ) -> [SplitPreviewPart] {
        let categories = categories(in: categoryText)
        guard categories.count >= 2, !isSignedInput(input) else { return [] }

        let amounts: [Decimal?] = input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? []
            : amountTerms(in: input).map { term in evaluateTerm(term).flatMap { $0 > 0 ? $0 : nil } }

        return (0..<max(categories.count, amounts.count)).map { index in
            SplitPreviewPart(
                id: index,
                category: index < categories.count ? categories[index] : nil,
                amount: index < amounts.count ? amounts[index] : nil
            )
        }
    }

    // MARK: - Typing helpers

    /// What the user is typing right now: only the part after the last `+`,
    /// so suggestions complete the category in hand and leave the rest alone.
    static func lastCategoryQuery(in text: String) -> String {
        guard let plus = text.lastIndex(of: "+") else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(text[text.index(after: plus)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Replaces just that last part with the picked category.
    static func completingLastCategory(in text: String, with category: String) -> String {
        guard let plus = text.lastIndex(of: "+") else { return category }
        return String(text[...plus]) + category
    }

    /// After picking a category, a trailing `+` is added while there are still
    /// more amounts than categories — so the next one can be typed straight
    /// away.
    static func afterPicking(
        _ category: String,
        in text: String,
        input: String
    ) -> String {
        let completed = completingLastCategory(in: text, with: category)
        let needsMore = !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isSignedInput(input)
            && categories(in: completed).count < amountTerms(in: input).count
        return needsMore ? completed + "+" : completed
    }

    /// Collapses runs of `+` and drops a leading one, so holding the key down
    /// doesn't produce an unparseable field.
    static func collapsingPluses(_ text: String) -> String {
        var collapsed = ""
        var lastWasPlus = false
        for character in text {
            if character == "+" {
                if lastWasPlus { continue }
                lastWasPlus = true
            } else if !character.isWhitespace {
                lastWasPlus = false
            }
            collapsed.append(character)
        }
        return collapsed.hasPrefix("+") ? String(collapsed.dropFirst()) : collapsed
    }
}
