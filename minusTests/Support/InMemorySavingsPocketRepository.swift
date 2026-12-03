//
//  InMemorySavingsPocketRepository.swift
//  minusTests
//

import Foundation
@testable import minus

final class InMemorySavingsPocketRepository: SavingsPocketRepository {
    private var pockets: [String: SavingsPocket] = [:]

    func getSavingsPockets() async throws -> [SavingsPocket] {
        pockets.values.sorted { $0.createdAt < $1.createdAt }
    }

    func save(savingsPockets: [SavingsPocket]) async throws {
        for pocket in savingsPockets {
            pockets[pocket.id] = pocket
        }
    }
}
