//
//  SavingsPocketCalculatorTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct SavingsPocketCalculatorTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func entry(
        _ amount: Decimal,
        pocket: String?,
        isWithdrawal: Bool = false,
        isDeleted: Bool = false
    ) -> Transaction {
        Transaction(
            id: UUID(), amount: amount, createdAt: Date(),
            clientGeneratedId: UUID().uuidString, periodId: UUID(),
            isDeleted: isDeleted,
            categoryId: UUID(), categoryName: "ahorro",
            isIncome: isWithdrawal,
            isAdjustment: pocket != nil,
            pocketExternalId: pocket
        )
    }

    private func pocket(_ id: String, name: String, target: Decimal? = nil) -> SavingsPocket {
        SavingsPocket(id: id, name: name, target: target, targetDate: nil, createdAt: Date())
    }

    // MARK: - Balances

    @Test func aPocketHoldsWhatWentInLessWhatCameOut() {
        let transactions = [
            entry(500, pocket: "7"),
            entry(300, pocket: "7"),
            entry(200, pocket: "7", isWithdrawal: true),
            entry(999, pocket: nil),           // not a pocket entry at all
            entry(100, pocket: "7", isDeleted: true)
        ]

        // A withdrawal is stored as income — a negative amount on the wire —
        // so the balance has to read the flag back as a sign.
        #expect(SavingsPocketCalculator.balances(in: transactions)["7"] == 600)
    }

    @Test func balancesAreKeptApartPerPocket() {
        let balances = SavingsPocketCalculator.balances(in: [
            entry(500, pocket: "7"),
            entry(250, pocket: "9")
        ])

        #expect(balances["7"] == 500)
        #expect(balances["9"] == 250)
    }

    @Test func statusesReportProgressTowardsATarget() {
        let statuses = SavingsPocketCalculator.statuses(
            of: [pocket("7", name: "viaje", target: 1000), pocket("9", name: "sin meta")],
            in: [entry(250, pocket: "7")]
        )

        let trip = statuses.first { $0.id == "7" }
        #expect(trip?.balance == 250)
        #expect(trip?.progress == 0.25)

        // Nothing to measure against means no bar to draw.
        #expect(statuses.first { $0.id == "9" }?.progress == nil)
    }

    @Test func flowSeparatesWhatWentInFromWhatCameBack() {
        let flow = SavingsPocketCalculator.flow(in: [
            entry(500, pocket: "7"),
            entry(200, pocket: "7", isWithdrawal: true),
            entry(100, pocket: "9")
        ])

        #expect(flow == PocketFlow(added: 600, withdrawn: 200))
    }

    @Test func flowIsNilWhenNothingMoved() {
        #expect(SavingsPocketCalculator.flow(in: [entry(999, pocket: nil)]) == nil)
    }

    // MARK: - Pocket ids

    @Test func newPocketIdsAreNumbersAndroidCanRead() {
        let id = SavingsPocketCalculator.newPocketId(at: date(2026, 12, 3))

        // Android parses pocket_id as a Long and drops anything else, so a
        // UUID here would quietly lose the pocket on import.
        #expect(Int64(id) != nil)
        #expect(Int64(id)! > 0)
    }

    // MARK: - The goal pocket

    @Test func settingAGoalCreatesTheNamelessPocket() {
        let preferences = SavingsPreferences(
            preset: .balanced, savingsGoalAmount: 20000, savingsGoalMonths: 10
        )

        let created = SavingsPocketCalculator.goalPocketUpdate(
            existing: nil, previous: nil, updated: preferences, today: date(2026, 12, 3)
        )

        #expect(created?.isGoalPocket == true)
        #expect(created?.target == 20000)
        #expect(created?.targetDate == date(2027, 10, 3))
    }

    @Test func noGoalMeansNoPocket() {
        let created = SavingsPocketCalculator.goalPocketUpdate(
            existing: nil, previous: nil, updated: .default, today: date(2026, 12, 3)
        )
        #expect(created == nil)
    }

    @Test func anUnchangedGoalLeavesItsDeadlineAlone() {
        let preferences = SavingsPreferences(
            preset: .balanced, savingsGoalAmount: 20000, savingsGoalMonths: 10
        )
        let existing = SavingsPocket(
            id: "1", name: "", target: 20000,
            targetDate: date(2027, 6, 1), createdAt: date(2026, 1, 1)
        )

        // Opening the screen must not push the deadline forward every time.
        #expect(SavingsPocketCalculator.goalPocketUpdate(
            existing: existing, previous: preferences, updated: preferences,
            today: date(2026, 12, 3)
        ) == nil)
    }

    @Test func changingTheHorizonRecomputesTheDeadline() {
        let previous = SavingsPreferences(
            preset: .balanced, savingsGoalAmount: 20000, savingsGoalMonths: 10
        )
        let updated = SavingsPreferences(
            preset: .balanced, savingsGoalAmount: 20000, savingsGoalMonths: 4
        )
        let existing = SavingsPocket(
            id: "1", name: "", target: 20000,
            targetDate: date(2027, 6, 1), createdAt: date(2026, 1, 1)
        )

        let reconciled = SavingsPocketCalculator.goalPocketUpdate(
            existing: existing, previous: previous, updated: updated, today: date(2026, 12, 3)
        )

        #expect(reconciled?.targetDate == date(2027, 4, 3))
        #expect(reconciled?.id == "1")
    }

    @Test func clearingTheGoalClearsTheTarget() {
        let existing = SavingsPocket(
            id: "1", name: "", target: 20000,
            targetDate: date(2027, 6, 1), createdAt: date(2026, 1, 1)
        )

        let reconciled = SavingsPocketCalculator.goalPocketUpdate(
            existing: existing, previous: nil, updated: .default, today: date(2026, 12, 3)
        )

        #expect(reconciled?.target == nil)
        #expect(reconciled?.targetDate == nil)
    }
}
