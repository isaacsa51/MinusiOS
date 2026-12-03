//
//  CategoryRepositoryImpl.swift
//  minus
//

import Foundation
import SwiftData

class CategoryRepositoryImpl: CategoryRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func getAllCategories() async throws -> [Category] {
        try fetchSorted(includeHidden: true)
    }

    func getActiveCategories() async throws -> [Category] {
        try fetchSorted(includeHidden: false)
    }

    func getCategory(named name: String) async throws -> Category? {
        try entity(named: name).map(Self.mapToDomain)
    }

    func findOrCreate(name: String) async throws -> Category? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let now = Date()
        if let existing = try entity(named: trimmed) {
            // Typing a hidden category again is how the user brings it back.
            existing.isHidden = false
            existing.usageCount += 1
            existing.lastUsedAt = now
            try context.save()
            return Self.mapToDomain(existing)
        }

        let created = CategoryEntity(
            id: UUID(),
            name: trimmed,
            usageCount: 1,
            lastUsedAt: now,
            createdAt: now
        )
        context.insert(created)
        try context.save()
        return Self.mapToDomain(created)
    }

    func save(category: Category) async throws {
        let id = category.id
        let predicate = #Predicate<CategoryEntity> { $0.id == id }
        var descriptor = FetchDescriptor<CategoryEntity>(predicate: predicate)
        descriptor.fetchLimit = 1

        if let existing = try context.fetch(descriptor).first {
            existing.name = category.name
            existing.isHidden = category.isHidden
            existing.usageCount = category.usageCount
            existing.lastUsedAt = category.lastUsedAt
            existing.limitAmount = category.limit.map { Self.double($0.amount) }
            existing.limitUnit = category.limit?.unit.rawValue
        } else {
            context.insert(
                CategoryEntity(
                    id: category.id,
                    name: category.name,
                    isHidden: category.isHidden,
                    usageCount: category.usageCount,
                    lastUsedAt: category.lastUsedAt,
                    createdAt: category.createdAt,
                    limitAmount: category.limit.map { Self.double($0.amount) },
                    limitUnit: category.limit?.unit.rawValue
                )
            )
        }

        try context.save()
    }

    private func fetchSorted(includeHidden: Bool) throws -> [Category] {
        let descriptor = FetchDescriptor<CategoryEntity>(
            predicate: includeHidden ? nil : #Predicate { $0.isHidden == false },
            sortBy: [
                SortDescriptor(\.usageCount, order: .reverse),
                SortDescriptor(\.name, order: .forward)
            ]
        )
        return try context.fetch(descriptor).map(Self.mapToDomain)
    }

    private func entity(named name: String) throws -> CategoryEntity? {
        var descriptor = FetchDescriptor<CategoryEntity>(
            predicate: #Predicate { $0.name == name }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func mapToDomain(_ entity: CategoryEntity) -> Category {
        Category(
            id: entity.id,
            name: entity.name,
            isHidden: entity.isHidden,
            usageCount: entity.usageCount,
            lastUsedAt: entity.lastUsedAt,
            createdAt: entity.createdAt,
            // Half a limit is no limit: the amount is what makes it one.
            limit: entity.limitAmount.map {
                CategoryLimit(amount: Decimal($0), unit: CategoryLimitUnit.from(entity.limitUnit))
            }
        )
    }

    private static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}
