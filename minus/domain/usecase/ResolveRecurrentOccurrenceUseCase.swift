//
//  ResolveRecurrentOccurrenceUseCase.swift
//  minus
//

import Foundation

/// Dealing with one occurrence of a recurring charge: paying it, or skipping
/// it on purpose. Either way the occurrence is recorded, so it stops being
/// counted as still owed.
class ResolveRecurrentOccurrenceUseCase {
    private let transactionRepository: TransactionRepository
    private let occurrenceRepository: RecurrentOccurrenceRepository
    private let addExpenseUseCase: AddNewExpenseUseCase

    init(
        transactionRepository: TransactionRepository,
        occurrenceRepository: RecurrentOccurrenceRepository,
        addExpenseUseCase: AddNewExpenseUseCase
    ) {
        self.transactionRepository = transactionRepository
        self.occurrenceRepository = occurrenceRepository
        self.addExpenseUseCase = addExpenseUseCase
    }

    /// Books the charge: records the occurrence and adds a real transaction
    /// from the template, so the money actually leaves the budget.
    func markPaid(
        _ transaction: Transaction,
        occurrenceDate: Date,
        calendar: Calendar = .current
    ) async throws {
        let template = try await template(for: transaction)

        try await occurrenceRepository.resolve(
            transactionExternalId: template.clientGeneratedId,
            occurrenceDate: occurrenceDate,
            as: .PAID
        )

        // A one-off: the template keeps the recurrence, and booking it again
        // every cycle would multiply the charge.
        try await addExpenseUseCase.execute(
            amount: template.amount,
            categoryName: template.categoryName,
            isCreditCardCharge: template.isCreditCardCharge,
            sourceTransactionId: template.id
        )

        rescheduleReminders(for: template, after: occurrenceDate, calendar: calendar)
    }

    /// Records that the user deliberately let this one go. No money moves.
    func skip(
        _ transaction: Transaction,
        occurrenceDate: Date,
        calendar: Calendar = .current
    ) async throws {
        let template = try await template(for: transaction)

        try await occurrenceRepository.resolve(
            transactionExternalId: template.clientGeneratedId,
            occurrenceDate: occurrenceDate,
            as: .SKIPPED
        )

        rescheduleReminders(for: template, after: occurrenceDate, calendar: calendar)
    }

    /// Resolving a copy must record the occurrence against the charge it came
    /// from, never against the copy.
    private func template(for transaction: Transaction) async throws -> Transaction {
        guard let sourceId = transaction.sourceTransactionId else { return transaction }
        return try await transactionRepository.getTransaction(id: sourceId) ?? transaction
    }

    /// Reminders are one-shot and only ever cover the next due date, so
    /// resolving an occurrence is what moves them onto the following cycle.
    private func rescheduleReminders(
        for template: Transaction,
        after occurrenceDate: Date,
        calendar: Calendar
    ) {
        guard let frequency = template.recurrentFrequency,
              let dayAfter = calendar.date(
                  byAdding: .day, value: 1, to: calendar.startOfDay(for: occurrenceDate)
              )
        else { return }

        RecurringNotificationService.schedule(
            transactionId: template.id,
            amount: template.amount,
            categoryName: template.categoryName,
            frequency: frequency,
            startDate: template.createdAt,
            endDate: template.recurrentEndDate,
            subscriptionDay: template.subscriptionDay,
            referenceDate: dayAfter
        )
    }
}
