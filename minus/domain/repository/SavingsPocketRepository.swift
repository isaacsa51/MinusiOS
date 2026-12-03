//
//  SavingsPocketRepository.swift
//  minus
//

import Foundation

/// Savings pockets. Created in the Android app for now — iOS stores them so a
/// CSV round trip keeps them, and so the savings screens can read them once
/// they exist.
protocol SavingsPocketRepository {
    /// Oldest first, the order they were created in.
    func getSavingsPockets() async throws -> [SavingsPocket]

    /// Upserts by `SavingsPocket.id`.
    func save(savingsPockets: [SavingsPocket]) async throws
}
