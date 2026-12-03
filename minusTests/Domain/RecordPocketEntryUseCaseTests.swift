//
//  RecordPocketEntryUseCaseTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct RecordPocketEntryUseCaseTests {
    private func makeFixture() async throws -> (RecordPocketEntryUseCase, InMemoryTransactionRepository) {
        let periods = InMemoryPeriodRepository()
        let transactions = InMemoryTransactionRepository()
        try await periods.save(period: PeriodKey(
            id: UUID(), startDate: Date(), endDate: nil, mappingNode: .activeBucket,
            totalBudget: 5000, currency: "EUR", remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly, daysInPeriod: 30
        ))
        return (
            RecordPocketEntryUseCase(
                transactionRepository: transactions, periodRepository: periods
            ),
            transactions
        )
    }

    private let pocket = SavingsPocket(
        id: "7", name: "viaje", target: 20000, targetDate: nil, createdAt: Date()
    )

    @Test func puttingMoneyAsideIsAnAdjustmentNotSpending() async throws {
        let (useCase, transactions) = try await makeFixture()

        try await useCase.deposit(500, into: pocket)

        let entry = try await transactions.getAllTransactions().first
        #expect(entry?.amount == 500)
        #expect(entry?.pocketExternalId == "7")
        #expect(entry?.categoryName == "viaje")
        // An adjustment moves the budget without buying anything, so it stays
        // out of every spending figure.
        #expect(entry?.isAdjustment == true)
        #expect(entry?.isIncome == false)
    }

    @Test func takingMoneyBackComesInAsIncome() async throws {
        let (useCase, transactions) = try await makeFixture()

        try await useCase.withdraw(200, from: pocket)

        let entry = try await transactions.getAllTransactions().first
        // A withdrawal is a negative amount on the wire, which this app stores
        // as a magnitude plus the flag.
        #expect(entry?.amount == 200)
        #expect(entry?.isIncome == true)
        #expect(entry?.isAdjustment == true)
    }

    @Test func aDepositAndAWithdrawalNetOutInTheBalance() async throws {
        let (useCase, transactions) = try await makeFixture()

        try await useCase.deposit(500, into: pocket)
        try await useCase.withdraw(200, from: pocket)

        let balances = SavingsPocketCalculator.balances(
            in: try await transactions.getAllTransactions()
        )
        #expect(balances["7"] == 300)
    }

    @Test func theGoalPocketIsLabelledRatherThanLeftBlank() async throws {
        let (useCase, transactions) = try await makeFixture()
        let goalPocket = SavingsPocket(
            id: "1", name: "", target: 9000, targetDate: nil, createdAt: Date()
        )

        try await useCase.deposit(100, into: goalPocket)

        #expect(try await transactions.getAllTransactions().first?.categoryName
                == goalPocket.displayName)
    }

    @Test func rejectsAnAmountThatIsNotMoney() async throws {
        let (useCase, _) = try await makeFixture()

        await #expect(throws: TransactionError.invalidAmount) {
            try await useCase.deposit(0, into: pocket)
        }
    }

    @Test func rejectsAnEntryWithNoActivePeriod() async throws {
        let useCase = RecordPocketEntryUseCase(
            transactionRepository: InMemoryTransactionRepository(),
            periodRepository: InMemoryPeriodRepository()
        )

        await #expect(throws: TransactionError.noActivePeriod) {
            try await useCase.deposit(100, into: pocket)
        }
    }
}
