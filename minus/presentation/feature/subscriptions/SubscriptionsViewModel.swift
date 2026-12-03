//
//  SubscriptionsViewModel.swift
//  minus
//

import Foundation

@MainActor
@Observable
class SubscriptionsViewModel {
    private(set) var overview: SubscriptionsOverview = .empty()
    private(set) var isLoading = true
    /// The charge whose actions are showing, keyed by `SubscriptionCharge.id`
    /// so two occurrences of the same charge don't open together.
    var expandedChargeId: String?
    var errorMessage: String?

    private let getOverviewUseCase: GetSubscriptionsOverviewUseCase
    private let resolveOccurrenceUseCase: ResolveRecurrentOccurrenceUseCase

    init(
        transactionRepo: TransactionRepository,
        periodRepo: PeriodRepository,
        categoryRepo: CategoryRepository,
        occurrenceRepo: RecurrentOccurrenceRepository
    ) {
        self.getOverviewUseCase = GetSubscriptionsOverviewUseCase(
            transactionRepository: transactionRepo,
            periodRepository: periodRepo,
            occurrenceRepository: occurrenceRepo
        )
        self.resolveOccurrenceUseCase = ResolveRecurrentOccurrenceUseCase(
            transactionRepository: transactionRepo,
            occurrenceRepository: occurrenceRepo,
            addExpenseUseCase: AddNewExpenseUseCase(
                repository: transactionRepo, periodRepo: periodRepo, categoryRepo: categoryRepo
            )
        )
    }

    func load() async {
        do {
            overview = try await getOverviewUseCase.execute()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func markPaid(_ transaction: Transaction, occurrenceDate: Date) async {
        await resolve {
            try await self.resolveOccurrenceUseCase.markPaid(
                transaction, occurrenceDate: occurrenceDate
            )
        }
    }

    func skip(_ transaction: Transaction, occurrenceDate: Date) async {
        await resolve {
            try await self.resolveOccurrenceUseCase.skip(
                transaction, occurrenceDate: occurrenceDate
            )
        }
    }

    /// Every resolution changes what is still owed, so the whole overview is
    /// rebuilt rather than patched in place.
    private func resolve(_ action: () async throws -> Void) async {
        do {
            try await action()
            expandedChargeId = nil
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Formatting

    func amountText(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        let formatted = formatter.string(from: amount as NSDecimalNumber) ?? "0"
        return "\(currencySymbol)\(formatted)"
    }

    var currencySymbol: String {
        Currency.find(byCode: overview.currency)?.symbol ?? "$"
    }

    /// What share of the period's budget is already spoken for. Nil when there
    /// is no budget to compare against.
    var committedShare: Double? {
        guard overview.periodBudgetTotal > 0 else { return nil }
        let share = NSDecimalNumber(decimal: overview.periodCommittedTotal).doubleValue
            / NSDecimalNumber(decimal: overview.periodBudgetTotal).doubleValue
        return min(max(share, 0), 1)
    }

    /// The days of the active period that actually carry a charge, in order.
    var chargeDays: [SubscriptionDay] {
        overview.chargesByDay
            .sorted { $0.key < $1.key }
            .map { SubscriptionDay(date: $0.key, charges: $0.value) }
    }

    /// Cycles that cost something, biggest first.
    var frequencyTotals: [FrequencyTotal] {
        RecurrentFrequency.allCases
            .compactMap { frequency in
                guard let amount = overview.monthlyTotalByFrequency[frequency], amount > 0
                else { return nil }
                return FrequencyTotal(frequency: frequency, amount: amount)
            }
            .sorted { $0.amount > $1.amount }
    }
}
