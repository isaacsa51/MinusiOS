//
//  SyncGoalPocketUseCase.swift
//  minus
//

import Foundation

/// Keeps the nameless goal pocket in step with the savings preferences, so
/// setting a goal creates something the balance can actually accumulate in.
class SyncGoalPocketUseCase {
    private let pocketRepository: SavingsPocketRepository
    private let preferencesRepository: SavingsPreferencesRepository

    init(
        pocketRepository: SavingsPocketRepository,
        preferencesRepository: SavingsPreferencesRepository
    ) {
        self.pocketRepository = pocketRepository
        self.preferencesRepository = preferencesRepository
    }

    /// `previous` lets the reconciliation tell a changed horizon from an
    /// unchanged one, which is what decides whether the deadline is recomputed.
    func execute(
        previous: SavingsPreferences? = nil,
        updated: SavingsPreferences? = nil,
        today: Date = Date()
    ) async throws {
        let preferences = updated ?? preferencesRepository.getSavingsPreferences()
        let existing = try await pocketRepository.getSavingsPockets().first { $0.isGoalPocket }

        guard let pocket = SavingsPocketCalculator.goalPocketUpdate(
            existing: existing, previous: previous, updated: preferences, today: today
        ) else { return }

        try await pocketRepository.save(savingsPockets: [pocket])
    }
}
