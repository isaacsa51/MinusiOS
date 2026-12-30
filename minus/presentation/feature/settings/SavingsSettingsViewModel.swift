//
//  SavingsSettingsViewModel.swift
//  minus
//

import Foundation

@MainActor
@Observable
class SavingsSettingsViewModel {
    /// The horizon a goal starts with, and the one the analytics screen
    /// assumes when there is none.
    static let defaultGoalPeriods = 6

    private(set) var preferences: SavingsPreferences
    var errorMessage: String?

    private let preferencesRepository: SavingsPreferencesRepository
    private let syncGoalPocketUseCase: SyncGoalPocketUseCase
    /// The last pocket update, which the next one waits for so two quick
    /// changes can't create two goal pockets.
    private(set) var pocketSync: Task<Void, Never>?

    init(
        preferencesRepo: SavingsPreferencesRepository,
        pocketRepo: SavingsPocketRepository
    ) {
        self.preferencesRepository = preferencesRepo
        self.preferences = preferencesRepo.getSavingsPreferences()
        self.syncGoalPocketUseCase = SyncGoalPocketUseCase(
            pocketRepository: pocketRepo, preferencesRepository: preferencesRepo
        )
    }

    var hasGoal: Bool { (preferences.savingsGoalAmount ?? 0) > 0 }

    func selectPreset(_ preset: SavingsSplitPreset) {
        update(preferences.applying(preset))
    }

    /// Needs and wants share whatever savings leaves, so the three always add
    /// up to a budget.
    func setSavingsPct(_ savingsPct: Int) {
        var updated = preferences
        updated.savingsPct = savingsPct
        let remaining = 100 - savingsPct
        updated.needsPct = (remaining * 5) / 8
        updated.wantsPct = remaining - updated.needsPct
        update(updated)
    }

    /// Nil leaves the goal without a deadline.
    func setGoalPeriods(_ periods: Int?) {
        var updated = preferences
        updated.savingsGoalMonths = periods
        update(updated)
    }

    /// Saves what was typed. A blank or zero clears the goal; text that isn't
    /// an amount is left alone rather than wiping what was already set.
    func commitGoal(_ text: String, locale: Locale = .current) {
        var updated = preferences
        switch GoalAmountText.parse(text, locale: locale) {
        case .invalid: return
        case .empty: updated.savingsGoalAmount = nil
        case .amount(let amount): updated.savingsGoalAmount = amount
        }
        update(updated)
    }

    /// Writes the preferences through and reconciles the goal pocket, so
    /// setting a goal here gives the analytics screen something to fill.
    private func update(_ updated: SavingsPreferences) {
        let previous = preferences
        guard updated != previous else { return }
        preferences = updated
        preferencesRepository.setSavingsPreferences(updated)

        pocketSync = Task { [pocketSync] in
            await pocketSync?.value
            do {
                try await syncGoalPocketUseCase.execute(previous: previous, updated: updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// The goal as text. The decimal pad types the separator of the user's
/// region, so both directions have to follow it.
enum GoalAmountText {
    enum Parsed: Equatable {
        case empty
        case invalid
        case amount(Decimal)
    }

    static func parse(_ text: String, locale: Locale) -> Parsed {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        let ungrouped = trimmed.replacingOccurrences(of: locale.groupingSeparator ?? ",", with: "")
        let normalized = ungrouped.replacingOccurrences(of: locale.decimalSeparator ?? ".", with: ".")
        guard normalized.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              normalized.filter({ $0 == "." }).count <= 1,
              let amount = Decimal(string: normalized)
        else { return .invalid }
        return amount > 0 ? .amount(amount) : .empty
    }

    static func text(for amount: Decimal?, locale: Locale) -> String {
        amount?.formatted(.number.precision(.fractionLength(0...2)).locale(locale)) ?? ""
    }
}
