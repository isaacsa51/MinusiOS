//
//  SubscriptionsViewModel.swift
//  minus
//

import SwiftUI

@MainActor
@Observable
class SubscriptionsViewModel {
    private(set) var overview: SubscriptionsOverview = .empty()
    private(set) var isLoading = true
    var errorMessage: String?

    private let getOverviewUseCase: GetSubscriptionsOverviewUseCase
    private let resolveOccurrenceUseCase: ResolveRecurrentOccurrenceUseCase
    private let deleteTransactionUseCase: DeleteTransactionUseCase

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
        self.deleteTransactionUseCase = DeleteTransactionUseCase(repository: transactionRepo)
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

    func delete(_ transaction: Transaction) async {
        await resolve {
            try await self.deleteTransactionUseCase.execute(transactionId: transaction.id)
        }
    }

    /// Every resolution changes what is still owed, so the whole overview is
    /// rebuilt rather than patched in place.
    private func resolve(_ action: () async throws -> Void) async {
        do {
            try await action()
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Formatting

    func amountText(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        // Whole amounts stay short; anything else shows its cents in full.
        var amount = amount, rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 0, .plain)
        formatter.minimumFractionDigits = amount == rounded ? 0 : 2
        formatter.maximumFractionDigits = 2
        let formatted = formatter.string(from: amount as NSDecimalNumber) ?? "0"
        return "\(currencySymbol)\(formatted)"
    }

    var currencySymbol: String {
        Currency.find(byCode: overview.currency)?.symbol ?? "$"
    }

    /// What share of the period's budget is already spoken for. Nil when there
    /// is no budget to compare against, or when it is open: a month of charges
    /// against a balance with no end isn't a share of anything.
    var committedShare: Double? {
        guard !overview.isOpenPeriod, overview.periodBudgetTotal > 0 else { return nil }
        let share = NSDecimalNumber(decimal: overview.periodCommittedTotal).doubleValue
            / NSDecimalNumber(decimal: overview.periodBudgetTotal).doubleValue
        return min(max(share, 0), 1)
    }

    // MARK: - What the calendar and the charts draw

    var calendarLayout: PeriodCalendarLayout {
        PeriodCalendarLayout(start: overview.periodStart, end: overview.periodEnd)
    }

    func charges(on day: Date) -> [SubscriptionCharge] {
        overview.chargesByDay[Calendar.current.startOfDay(for: day)] ?? []
    }

    var periodCharges: [SubscriptionCharge] {
        overview.chargesByDay.values.flatMap { $0 }
    }

    func name(of transaction: Transaction) -> String {
        guard let name = transaction.categoryName, !name.isEmpty else {
            return String(localized: "Uncategorized")
        }
        return name
    }

    /// One colour per category, the same in the calendar, the charts and the
    /// lists.
    func color(for transaction: Transaction) -> Color {
        Color.categorical(at: overview.categoryNames.firstIndex(of: transaction.categoryName ?? "") ?? 0)
    }

    /// A skipped charge stays on the calendar, faded.
    func dotColors(for charges: [SubscriptionCharge]) -> [Color] {
        charges.map { color(for: $0.transaction).opacity($0.status == .skipped ? 0.45 : 1) }
    }

    func categoryShares(of charges: [SubscriptionCharge]) -> [CategoryShare] {
        Dictionary(grouping: charges) { name(of: $0.transaction) }
            .map { name, group in
                let amount = group.reduce(Decimal.zero) { $0 + $1.transaction.amount }
                return CategoryShare(
                    name: name,
                    amount: amount,
                    amountText: amountText(amount),
                    color: color(for: group[0].transaction)
                )
            }
            .sorted { ($1.amount, $0.name) < ($0.amount, $1.name) }
    }

    func rangeText(from start: Date, to end: Date) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(start.formatted(format)) – \(end.formatted(format))"
    }

    func accessibilityLabel(for day: Date, format: Date.FormatStyle) -> String {
        ([day.formatted(format)] + charges(on: day).map {
            "\(name(of: $0.transaction)) \(amountText($0.transaction.amount))"
        }).joined(separator: ", ")
    }

    /// "In 4 days (Jan 2)": the distance first, the date to back it up.
    static func dueText(for date: Date, today: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)
        ).day ?? 0
        let dateText = date.formatted(.dateTime.month(.abbreviated).day())

        switch days {
        case ...0: return String(localized: "Today")
        case 1: return String(localized: "Tomorrow")
        case 2..<7: return String(localized: "In \(days) days (\(dateText))")
        case 7..<14: return String(localized: "In 1 week (\(dateText))")
        default: return String(localized: "In \(days / 7) weeks (\(dateText))")
        }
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
