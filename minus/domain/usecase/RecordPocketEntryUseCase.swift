//
//  RecordPocketEntryUseCase.swift
//  minus
//

import Foundation

/// Moving money into a savings pocket, or taking it back out.
///
/// Both are adjustments rather than spending: putting money aside takes it out
/// of what's spendable without buying anything, and withdrawing is the reverse.
/// That keeps pocket entries out of every spending figure, the way Android
/// treats them.
class RecordPocketEntryUseCase {
    private let transactionRepository: TransactionRepository
    private let periodRepository: PeriodRepository

    init(transactionRepository: TransactionRepository, periodRepository: PeriodRepository) {
        self.transactionRepository = transactionRepository
        self.periodRepository = periodRepository
    }

    /// Money out of the budget and into the pocket.
    func deposit(
        _ amount: Decimal,
        into pocket: SavingsPocket,
        at date: Date = Date()
    ) async throws {
        try await record(amount, pocket: pocket, isWithdrawal: false, date: date)
    }

    /// Money out of the pocket and back into the budget.
    func withdraw(
        _ amount: Decimal,
        from pocket: SavingsPocket,
        at date: Date = Date()
    ) async throws {
        try await record(amount, pocket: pocket, isWithdrawal: true, date: date)
    }

    private func record(
        _ amount: Decimal,
        pocket: SavingsPocket,
        isWithdrawal: Bool,
        date: Date
    ) async throws {
        let magnitude = amount < 0 ? -amount : amount
        guard magnitude > 0 else { throw TransactionError.invalidAmount }

        guard let activePeriod = try await periodRepository.getActivePeriod() else {
            throw TransactionError.noActivePeriod
        }

        try await transactionRepository.save(transaction: Transaction(
            id: UUID(),
            amount: magnitude,
            createdAt: date,
            clientGeneratedId: UUID().uuidString,
            periodId: activePeriod.id,
            categoryId: UUID(),
            // The pocket's own name is the label, so the entry reads as what it
            // is wherever transactions are listed.
            categoryName: pocket.displayName,
            // A withdrawal comes back as income on the wire — a negative
            // amount — which this app stores as a magnitude plus the flag.
            isIncome: isWithdrawal,
            isAdjustment: true,
            pocketExternalId: pocket.id
        ))
    }
}
