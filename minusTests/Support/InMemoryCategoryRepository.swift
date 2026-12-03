//
//  InMemoryCategoryRepository.swift
//  minusTests
//

import Foundation
@testable import minus

// `Category` is qualified throughout: the Testing module exports one too, so
// the bare name is ambiguous inside the test target.
final class InMemoryCategoryRepository: CategoryRepository {
    private var storage: [UUID: minus.Category] = [:]

    func getAllCategories() async throws -> [minus.Category] {
        sorted(storage.values)
    }

    func getActiveCategories() async throws -> [minus.Category] {
        sorted(storage.values.filter { !$0.isHidden })
    }

    func getCategory(named name: String) async throws -> minus.Category? {
        storage.values.first { $0.name == name }
    }

    func findOrCreate(name: String) async throws -> minus.Category? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let now = Date()
        if var existing = storage.values.first(where: { $0.name == trimmed }) {
            existing.isHidden = false
            existing.usageCount += 1
            existing.lastUsedAt = now
            storage[existing.id] = existing
            return existing
        }

        let created = minus.Category(
            id: UUID(), name: trimmed, usageCount: 1, lastUsedAt: now, createdAt: now
        )
        storage[created.id] = created
        return created
    }

    func save(category: minus.Category) async throws {
        storage[category.id] = category
    }

    private func sorted(_ categories: some Collection<minus.Category>) -> [minus.Category] {
        categories.sorted {
            $0.usageCount == $1.usageCount ? $0.name < $1.name : $0.usageCount > $1.usageCount
        }
    }
}
