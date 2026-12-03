//
//  CategoryRepository.swift
//  minus
//

import Foundation

protocol CategoryRepository {
    /// Every category, hidden ones included. Most used first, then by name —
    /// the order Android's own category list uses.
    func getAllCategories() async throws -> [Category]

    /// What the editor offers: visible categories only, in the same order.
    func getActiveCategories() async throws -> [Category]

    func getCategory(named name: String) async throws -> Category?

    /// Resolves what the user typed into a stored category: returns the
    /// existing row, creating it when there is none. A category that was hidden
    /// comes back visible, and the usage count goes up either way — so this is
    /// the call that records a category was used, not a plain lookup.
    ///
    /// Returns nil for a blank name: an uncategorized transaction has no
    /// category row to point at.
    func findOrCreate(name: String) async throws -> Category?

    /// Upserts by id. Used for the things the user edits directly — the
    /// spending limit and the hidden flag.
    func save(category: Category) async throws
}
