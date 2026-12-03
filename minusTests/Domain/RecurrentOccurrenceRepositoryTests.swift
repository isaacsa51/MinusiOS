//
//  RecurrentOccurrenceRepositoryTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

/// Covers the `resolve` default implementation every conformance inherits —
/// the call the subscriptions screen will use to mark one charge paid.
struct RecurrentOccurrenceRepositoryTests {
    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: dayOfMonth))!
    }

    @Test func resolveRecordsASingleOccurrence() async throws {
        let repo = InMemoryRecurrentOccurrenceRepository()

        try await repo.resolve(
            transactionExternalId: "287", occurrenceDate: day(2026, 11, 22), as: .PAID
        )

        let occurrences = try await repo.getRecurrentOccurrences()
        #expect(occurrences.count == 1)
        #expect(occurrences.first?.transactionExternalId == "287")
        #expect(occurrences.first?.status == .PAID)
    }

    @Test func resolvingTheSameOccurrenceAgainChangesItsStatusInPlace() async throws {
        let repo = InMemoryRecurrentOccurrenceRepository()
        let date = day(2026, 11, 22)

        try await repo.resolve(transactionExternalId: "287", occurrenceDate: date, as: .PAID)
        try await repo.resolve(transactionExternalId: "287", occurrenceDate: date, as: .SKIPPED)

        // Identity is the transaction plus the day, never the status.
        let occurrences = try await repo.getRecurrentOccurrences()
        #expect(occurrences.count == 1)
        #expect(occurrences.first?.status == .SKIPPED)
    }

    @Test func occurrencesOfTheSameChargeOnDifferentDaysAreSeparate() async throws {
        let repo = InMemoryRecurrentOccurrenceRepository()

        try await repo.resolve(
            transactionExternalId: "287", occurrenceDate: day(2026, 11, 22), as: .PAID
        )
        try await repo.resolve(
            transactionExternalId: "287", occurrenceDate: day(2026, 12, 22), as: .PAID
        )

        #expect(try await repo.getRecurrentOccurrences().count == 2)
    }

    @Test func theTimeOfDayDoesNotCreateASecondRow() async throws {
        let repo = InMemoryRecurrentOccurrenceRepository()
        let midnight = day(2026, 11, 22)
        let afternoon = Calendar.current.date(byAdding: .hour, value: 15, to: midnight)!

        try await repo.resolve(transactionExternalId: "287", occurrenceDate: midnight, as: .PAID)
        try await repo.resolve(transactionExternalId: "287", occurrenceDate: afternoon, as: .SKIPPED)

        let occurrences = try await repo.getRecurrentOccurrences()
        #expect(occurrences.count == 1)
        #expect(occurrences.first?.occurrenceDate == midnight)
        #expect(occurrences.first?.status == .SKIPPED)
    }
}
