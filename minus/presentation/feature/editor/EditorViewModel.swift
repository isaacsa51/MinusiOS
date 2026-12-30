//
//  EditorViewModel.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import SwiftUI

enum TransactionMode {
    case expense
    case income
    case decrease
}

@MainActor
@Observable
class EditorViewModel {
    private(set) var rawAmount: String = "0"
    private(set) var transactionMode: TransactionMode = .expense
    
    var categoryText: String = ""
    var extraNoteText: String = ""
    
    private(set) var storedCategories: [Category] = []
    private(set) var recentTransactions: [Transaction] = []
    
    var errorMessage: String?
    
    var onTransactionSaved: (() async -> Void)?

    // Edit mode state
    private(set) var editingTransactionId: UUID?
    var editingDate: Date?
    
    var isEditing: Bool { editingTransactionId != nil }

    // Recurrence state
    var isRecurring: Bool = false
    var selectedFrequency: RecurrentFrequency = .MONTHLY
    var subscriptionDay: Int = Calendar.current.component(.day, from: Date())
    var recurrentEndDate: Date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    var showRecurrenceOptions: Bool = false
    var isCreditCardCharge: Bool = false

    private var dotTapCount: Int = 0
    private static let debugTriggerTapCount = 5
    


    var isIncomeOrDecreaseMode: Bool {
        transactionMode == .income || transactionMode == .decrease
    }

    var hasValue: Bool {
        rawAmount != "0" || isIncomeOrDecreaseMode
    }
    
    var hasExpression: Bool {
        rawAmount.contains(where: { Self.operatorSet.contains($0) })
    }

    var amount: String {
        let formatted = formatExpression(rawAmount)
        switch transactionMode {
        case .expense:
            return formatted
        case .income:
            return "+$\(formatted)"
        case .decrease:
            return "\u{2212}$\(formatted)"
        }
    }
    
    var expressionResult: String? {
        guard hasExpression else { return nil }
        guard let last = rawAmount.last, !Self.operatorSet.contains(last), last != "." else { return nil }
        guard let value = evaluate(rawAmount), value.isFinite else { return nil }
        let raw = formatResult(value)
        return "= \(CurrencyInputFormatter.formatWithSymbol(raw))"
    }
    
    private let addExpenseUseCase: AddNewExpenseUseCase
    private let editTransactionUseCase: EditTransactionUseCase
    private let sendDebugNotificationsUseCase = SendDebugNotificationsUseCase()
    private let transactionRepository: TransactionRepository
    private let categoryRepository: CategoryRepository
    private let getCategoryLimitsUseCase: GetCategoryLimitsUseCase

    /// The limit on whatever category is typed right now, if it has one.
    private(set) var activeCategoryLimit: CategoryLimitStatus?

    private static let operatorSet: Set<Character> = ["+", "-", "*", "/"]

    init(
        transactionRepo: TransactionRepository,
        periodRepo: PeriodRepository,
        categoryRepo: CategoryRepository
    ) {
        self.transactionRepository = transactionRepo
        self.categoryRepository = categoryRepo
        self.addExpenseUseCase = AddNewExpenseUseCase(
            repository: transactionRepo,
            periodRepo: periodRepo,
            categoryRepo: categoryRepo
        )
        self.editTransactionUseCase = EditTransactionUseCase(repository: transactionRepo)
        self.getCategoryLimitsUseCase = GetCategoryLimitsUseCase(
            categoryRepository: categoryRepo,
            transactionRepository: transactionRepo,
            periodRepository: periodRepo
        )
    }

    /// Looks up the limit for whatever is typed in the category field. Called
    /// as the text changes, so the strip under the field tracks it.
    func refreshCategoryLimit() async {
        let name = categoryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            activeCategoryLimit = nil
            return
        }
        activeCategoryLimit = try? await getCategoryLimitsUseCase.execute(forCategoryNamed: name)
    }

    /// The amount on the numpad right now, expression and all. Nil when there
    /// isn't a usable number yet.
    var currentAmount: Decimal? {
        if hasExpression {
            guard let result = evaluate(rawAmount), result.isFinite, result > 0 else { return nil }
            return Decimal(string: formatResult(result)) ?? Decimal(result)
        }
        guard let value = Decimal(string: rawAmount), value > 0 else { return nil }
        return value
    }

    /// What the typed amount would add to the category's limit. Only a plain
    /// expense counts: an income or a decrease doesn't spend the category, and
    /// a split lands on several at once rather than on this one.
    var pendingAmountForLimit: Decimal? {
        guard transactionMode == .expense, splitPreview.isEmpty else { return nil }
        return currentAmount
    }

    // MARK: - Splitting across categories

    /// How the typed amount and categories line up, while they're being typed.
    /// Empty when this isn't a split at all.
    var splitPreview: [SplitPreviewPart] {
        guard !isExistingCategory(categoryText) else { return [] }
        return SplitExpenseCalculator.preview(
            input: rawAmount, categoryText: categoryText, evaluateTerm: evaluateTerm
        )
    }

    /// A category the user already has can legitimately contain a `+` in its
    /// name, and then the field names one category rather than several.
    private func isExistingCategory(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return savedCategories.contains { $0.name == trimmed }
    }

    /// One term of a split, which may itself be an expression.
    private func evaluateTerm(_ term: String) -> Decimal? {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains(where: { Self.operatorSet.contains($0) }) {
            guard let result = evaluate(trimmed), result.isFinite, result > 0 else { return nil }
            return Decimal(string: formatResult(result)) ?? Decimal(result)
        }
        return Decimal(string: trimmed)
    }


    
    func startEditing(
        id: UUID,
        amount: Double,
        categoryName: String?,
        date: Date,
        isIncome: Bool = false,
        extraNote: String? = nil
    ) {
        editingTransactionId = id
        editingDate = date
        transactionMode = isIncome ? .income : .expense
        
        let formatted = String(format: "%.2f", amount)
        var result = formatted
        if result.contains(".") {
            while result.hasSuffix("0") { result.removeLast() }
            if result.hasSuffix(".") { result.removeLast() }
        }
        rawAmount = result
        categoryText = categoryName ?? ""
        extraNoteText = extraNote ?? ""
    }
    
    func processNumber(button: NumpadButtonArgs) {
        if button.type == .action, button.label == "." {
            dotTapCount += 1
        } else {
            dotTapCount = 0
        }

        if button.type == .number, let numberValue = button.label {
            let segment = currentNumberSegment()
            if let dotIndex = segment.firstIndex(of: ".") {
                let decimals = segment[segment.index(after: dotIndex)...]
                if decimals.count >= 2 { return }
            }
            if rawAmount == "0" {
                rawAmount = numberValue
            } else if segment == "0" {
                rawAmount = String(rawAmount.dropLast()) + numberValue
            } else {
                rawAmount += numberValue
            }
        }
        
        if button.type == .op {
            handleOperator(button)
        }
        
        if button.type == .action, button.icon == "delete.left" {
            if rawAmount.count > 1 {
                rawAmount.removeLast()
            } else if rawAmount == "0" && isIncomeOrDecreaseMode {
                transactionMode = .expense
            } else {
                rawAmount = "0"
            }
        }
                
        if button.type == .action, button.label == "." {
            let segment = currentNumberSegment()
            if !segment.contains(".") {
                if segment.isEmpty {
                    rawAmount += "0."
                } else {
                    rawAmount += "."
                }
            }
        }
    }
    
    private func handleOperator(_ button: NumpadButtonArgs) {
        if button.icon == "equal" {
            if hasExpression, let result = evaluate(rawAmount), result.isFinite, result >= 0 {
                rawAmount = formatResult(result)
            }
            return
        }
        
        if rawAmount == "0" {
            if button.icon == "plus" {
                transactionMode = .income
            } else if button.icon == "minus" {
                transactionMode = .decrease
            }
            return
        }
        guard let lastChar = rawAmount.last else { return }
        
        let op: String
        switch button.icon {
        case "plus": op = "+"
        case "minus": op = "-"
        case "multiply": op = "*"
        case "divide": op = "/"
        default: return
        }
        
        if Self.operatorSet.contains(lastChar) {
            rawAmount = String(rawAmount.dropLast()) + op
        } else if lastChar == "." {
            rawAmount = String(rawAmount.dropLast()) + op
        } else {
            rawAmount += op
        }
    }
    
    private func currentNumberSegment() -> String {
        if let lastOpIndex = rawAmount.lastIndex(where: { Self.operatorSet.contains($0) }) {
            return String(rawAmount[rawAmount.index(after: lastOpIndex)...])
        }
        return rawAmount
    }
    
    private func evaluate(_ expr: String) -> Double? {
        var numbers: [Double] = []
        var ops: [Character] = []
        var current = ""
        
        for char in expr {
            if Self.operatorSet.contains(char) {
                guard let num = Double(current) else { return nil }
                numbers.append(num)
                ops.append(char)
                current = ""
            } else {
                current += String(char)
            }
        }
        guard let lastNum = Double(current) else { return nil }
        numbers.append(lastNum)
        
        var i = 0
        while i < ops.count {
            if ops[i] == "*" || ops[i] == "/" {
                if ops[i] == "/" && numbers[i + 1] == 0 { return nil }
                let result = ops[i] == "*" ? numbers[i] * numbers[i + 1] : numbers[i] / numbers[i + 1]
                numbers[i] = result
                numbers.remove(at: i + 1)
                ops.remove(at: i)
            } else {
                i += 1
            }
        }
        
        var result = numbers[0]
        for i in 0..<ops.count {
            if ops[i] == "+" {
                result += numbers[i + 1]
            } else {
                result -= numbers[i + 1]
            }
        }
        
        return result
    }
    
    private func formatExpression(_ expr: String) -> String {
        var result = ""
        var currentNumber = ""
        
        for char in expr {
            if Self.operatorSet.contains(char) {
                result += CurrencyInputFormatter.format(currentNumber)
                switch char {
                case "+": result += "+"
                case "-": result += "−"
                case "*": result += "×"
                case "/": result += "÷"
                default: break
                }
                currentNumber = ""
            } else {
                currentNumber += String(char)
            }
        }
        result += CurrencyInputFormatter.format(currentNumber)
        return result
    }
    
    private func formatResult(_ value: Double) -> String {
        let raw = String(format: "%.2f", value)
        var result = raw
        if result.contains(".") {
            while result.hasSuffix("0") { result.removeLast() }
            if result.hasSuffix(".") { result.removeLast() }
        }
        return result
    }
    
    func saveTransaction() {
        if dotTapCount >= Self.debugTriggerTapCount {
            dotTapCount = 0
            sendDebugNotificationsUseCase.execute()
            clearAll()
            return
        }

        switch SplitExpenseCalculator.outcome(
            input: rawAmount,
            categoryText: categoryText,
            isExistingCategory: { [weak self] in self?.isExistingCategory($0) ?? false },
            evaluateTerm: { [weak self] in self?.evaluateTerm($0) }
        ) {
        case .split(let parts):
            saveSplit(parts)
            return
        case .mismatch(let amounts, let categories):
            errorMessage = String(
                localized: "\(amounts) amounts for \(categories) categories — give each category its own amount."
            )
            return
        case .invalidAmount:
            errorMessage = String(localized: "Every part of a split needs an amount above zero.")
            return
        case .notSplit:
            break
        }

        guard let amountValue = currentAmount else { return }
        
        let trimmed = categoryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let categoryName: String?
        if trimmed.isEmpty {
            switch transactionMode {
            case .income: categoryName = "Unnamed income"
            case .decrease: categoryName = "Unnamed decrease"
            case .expense: categoryName = nil
            }
        } else {
            categoryName = trimmed
        }
        let isIncome = transactionMode == .income
        // Both income and decreases are adjustments, matching how Android marks
        // a leading `+` or `-` on the numpad. The CSV carries it, and Android
        // keeps adjustments out of its spending analytics.
        let isAdjustment = isIncomeOrDecreaseMode
        let trimmedNote = extraNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let note: String? = trimmedNote.isEmpty ? nil : trimmedNote
        // The category row is created and its usage recorded inside
        // `AddNewExpenseUseCase`; the list on screen is reloaded from the store
        // once the save lands, rather than guessed at here.

        if let editId = editingTransactionId {
            Task {
                do {
                    try await editTransactionUseCase.execute(
                        transactionId: editId,
                        newAmount: amountValue,
                        newCategoryName: categoryName,
                        newDate: editingDate,
                        newIsIncome: isIncome,
                        // Only ever promotes: `startEditing` shows a decrease as
                        // a plain expense, so leaving the mode alone must not
                        // quietly strip the flag off an imported adjustment.
                        newIsAdjustment: isAdjustment ? true : nil,
                        // Always .some: the editor shows the whole note, so an
                        // emptied field means the user cleared it on purpose.
                        newExtraNote: .some(note)
                    )
                    await loadSavedCategories()
                    await onTransactionSaved?()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } else {
            let frequency: RecurrentFrequency? = isRecurring ? selectedFrequency : nil
            let endDate: Date? = isRecurring ? recurrentEndDate : nil
            let dayOfMonth: Int? = (isRecurring && selectedFrequency == .MONTHLY) ? subscriptionDay : nil

            Task {
                do {
                    try await addExpenseUseCase.execute(
                        amount: amountValue,
                        categoryName: categoryName,
                        isIncome: isIncome,
                        isAdjustment: isAdjustment,
                        isCreditCardCharge: isCreditCardCharge,
                        recurrentFrequency: frequency,
                        recurrentEndDate: endDate,
                        subscriptionDay: dayOfMonth,
                        extraNote: note
                    )
                    await loadSavedCategories()
                    await onTransactionSaved?()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
        
        rawAmount = "0"
        categoryText = ""
        extraNoteText = ""
        editingTransactionId = nil
        editingDate = nil
        transactionMode = .expense
        isCreditCardCharge = false
        resetRecurrence()
    }

    /// The suggestion list comes straight from the category table, already
    /// ordered most-used first. It used to be rebuilt from every transaction on
    /// each call, which could not carry a usage count or a hidden flag.
    /// Books one transaction per part. They are separate expenses once saved:
    /// each lands on its own category, which is the whole point of splitting.
    private func saveSplit(_ parts: [ExpenseSplit]) {
        guard editingTransactionId == nil else {
            errorMessage = String(localized: "Edit one transaction at a time — a split can't replace it.")
            return
        }
        guard !isRecurring else {
            errorMessage = String(localized: "A recurring payment can't be split across categories.")
            return
        }

        let trimmedNote = extraNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let note: String? = trimmedNote.isEmpty ? nil : trimmedNote

        Task {
            do {
                for part in parts {
                    try await addExpenseUseCase.execute(
                        amount: part.amount,
                        categoryName: part.category,
                        isCreditCardCharge: isCreditCardCharge,
                        extraNote: note
                    )
                }
                await loadSavedCategories()
                await onTransactionSaved?()
                clearAll()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func loadSavedCategories() async {
        do {
            storedCategories = try await categoryRepository.getActiveCategories()
            recentTransactions = try await transactionRepository.getAllTransactions()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The chips, ordered by what the user usually spends on around this hour
    /// for about this much. Falls back to the stored order — most used first.
    var savedCategories: [Category] {
        CategorySuggestionRanker.rank(
            storedCategories,
            history: recentTransactions,
            typedAmount: currentAmount
        )
    }
    
    func clearAll() {
        rawAmount = "0"
        categoryText = ""
        extraNoteText = ""
        editingTransactionId = nil
        editingDate = nil
        transactionMode = .expense
        isCreditCardCharge = false
        resetRecurrence()
    }

    func resetRecurrence() {
        isRecurring = false
        selectedFrequency = .MONTHLY
        subscriptionDay = Calendar.current.component(.day, from: Date())
        recurrentEndDate = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
        showRecurrenceOptions = false
    }
    
    /// Picking a chip replaces only the category being typed — the part after
    /// the last `+` — and leaves a trailing `+` while there are still amounts
    /// without a category of their own.
    /// The categories to list above the category field, narrowed down to what
    /// is being typed.
    ///
    /// Only the last name of a split counts as being typed, and the ones
    /// already in it are left out. A name that is already a category isn't a
    /// search: reopening the field is for changing it, so everything shows.
    func quickPickCategories(alphabetically: Bool) -> [Category] {
        var categories = savedCategories

        if !isExistingCategory(categoryText) {
            let names = categoryText.split(separator: "+", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let query = names.last ?? ""
            let picked = Set(names.dropLast())
            let isWholeName = categories.contains { $0.name == query }

            categories = categories.filter { category in
                !picked.contains(category.name)
                    && (query.isEmpty || isWholeName || category.name.localizedStandardContains(query))
            }
        }

        guard alphabetically else { return categories }
        return categories.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func selectCategory(_ category: Category) {
        categoryText = SplitExpenseCalculator.afterPicking(
            category.name, in: categoryText, input: rawAmount
        )
    }
}
