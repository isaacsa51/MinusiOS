//
//  UserDefaultsSavingsPreferencesRepository.swift
//  minus
//

import Foundation

class UserDefaultsSavingsPreferencesRepository: SavingsPreferencesRepository {
    private static let key = "savingsPreferences"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func getSavingsPreferences() -> SavingsPreferences {
        guard let data = defaults.data(forKey: Self.key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return .default }
        return stored.toDomain()
    }

    func setSavingsPreferences(_ preferences: SavingsPreferences) {
        guard let data = try? JSONEncoder().encode(Stored(preferences)) else { return }
        defaults.set(data, forKey: Self.key)
        NotificationCenter.default.post(name: .savingsPreferencesDidChange, object: nil)
    }

    /// Stored shape, kept apart from the domain type so the model can change
    /// without silently invalidating what's on disk. The goal amount is a
    /// string to keep `Decimal` exact through JSON.
    private struct Stored: Codable {
        let preset: String
        let needsPct: Int
        let wantsPct: Int
        let savingsPct: Int
        let savingsGoalAmount: String?
        let savingsGoalMonths: Int?

        init(_ preferences: SavingsPreferences) {
            preset = preferences.preset.rawValue
            needsPct = preferences.needsPct
            wantsPct = preferences.wantsPct
            savingsPct = preferences.savingsPct
            savingsGoalAmount = preferences.savingsGoalAmount.map { "\($0)" }
            savingsGoalMonths = preferences.savingsGoalMonths
        }

        func toDomain() -> SavingsPreferences {
            SavingsPreferences(
                // Values written before the preset was stored fall back to
                // whichever split they match.
                preset: SavingsSplitPreset(rawValue: preset)
                    ?? .matching(needsPct: needsPct, wantsPct: wantsPct, savingsPct: savingsPct),
                needsPct: needsPct,
                wantsPct: wantsPct,
                savingsPct: savingsPct,
                savingsGoalAmount: savingsGoalAmount.flatMap { Decimal(string: $0) },
                savingsGoalMonths: savingsGoalMonths
            )
        }
    }
}
