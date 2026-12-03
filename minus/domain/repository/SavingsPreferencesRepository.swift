//
//  SavingsPreferencesRepository.swift
//  minus
//

import Foundation

protocol SavingsPreferencesRepository {
    func getSavingsPreferences() -> SavingsPreferences
    func setSavingsPreferences(_ preferences: SavingsPreferences)
}

extension Notification.Name {
    static let savingsPreferencesDidChange = Notification.Name("savingsPreferencesDidChange")
}
