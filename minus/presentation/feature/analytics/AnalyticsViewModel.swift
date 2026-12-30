//
//  AnalyticsViewModel.swift
//  minus
//

import SwiftUI

@MainActor
@Observable
class AnalyticsViewModel {
    var displayedPeriod: PeriodKey?
    var analytics: PeriodAnalytics = .empty
    var isLoading = true
    var errorMessage: String?

    private let getCurrentPeriodUseCase: GetCurrentPeriodIdIUseCase
    private let getPeriodUseCase: GetPeriodUseCase
    private let getPeriodAnalyticsUseCase: GetPeriodAnalyticsUseCase
    private let transactionRepository: TransactionRepository
    private let pocketRepository: (any SavingsPocketRepository)?
    private let preferencesRepository: (any SavingsPreferencesRepository)?
    private let recordPocketEntryUseCase: RecordPocketEntryUseCase?
    private let syncGoalPocketUseCase: SyncGoalPocketUseCase?
    private let getCategoryLimitsUseCase: GetCategoryLimitsUseCase?
    private let setCategoryLimitUseCase: SetCategoryLimitUseCase?
    private let getPlannedOverviewUseCase: GetSubscriptionsOverviewUseCase?

    /// Savings is optional so the categories-graph tests, which care about
    /// nothing else, can build this without a pocket store.
    init(
        periodRepo: PeriodRepository,
        transactionRepo: TransactionRepository,
        pocketRepo: (any SavingsPocketRepository)? = nil,
        savingsPreferencesRepo: (any SavingsPreferencesRepository)? = nil,
        categoryRepo: (any CategoryRepository)? = nil,
        occurrenceRepo: (any RecurrentOccurrenceRepository)? = nil
    ) {
        self.getPlannedOverviewUseCase = occurrenceRepo.map {
            GetSubscriptionsOverviewUseCase(
                transactionRepository: transactionRepo,
                periodRepository: periodRepo,
                occurrenceRepository: $0
            )
        }
        self.getCurrentPeriodUseCase = GetCurrentPeriodIdIUseCase(repository: periodRepo)
        self.getPeriodUseCase = GetPeriodUseCase(repository: periodRepo)
        self.getPeriodAnalyticsUseCase = GetPeriodAnalyticsUseCase(transactionRepository: transactionRepo)
        self.transactionRepository = transactionRepo
        self.pocketRepository = pocketRepo
        self.preferencesRepository = savingsPreferencesRepo
        self.recordPocketEntryUseCase = RecordPocketEntryUseCase(
            transactionRepository: transactionRepo, periodRepository: periodRepo
        )
        if let pocketRepo, let savingsPreferencesRepo {
            self.syncGoalPocketUseCase = SyncGoalPocketUseCase(
                pocketRepository: pocketRepo, preferencesRepository: savingsPreferencesRepo
            )
        } else {
            self.syncGoalPocketUseCase = nil
        }
        self.savingsPreferences = savingsPreferencesRepo?.getSavingsPreferences() ?? .default
        if let categoryRepo {
            self.getCategoryLimitsUseCase = GetCategoryLimitsUseCase(
                categoryRepository: categoryRepo,
                transactionRepository: transactionRepo,
                periodRepository: periodRepo
            )
            self.setCategoryLimitUseCase = SetCategoryLimitUseCase(categoryRepository: categoryRepo)
        } else {
            self.getCategoryLimitsUseCase = nil
            self.setCategoryLimitUseCase = nil
        }
    }

    // MARK: - Planned expenses

    /// Different planned expenses falling in the active period, or every
    /// running one when none does. Zero only when nothing is planned at all.
    private(set) var plannedCount = 0

    func loadPlanned() async {
        guard let getPlannedOverviewUseCase else { return }
        do {
            let overview = try await getPlannedOverviewUseCase.execute()
            let inPeriod = overview.plannedInPeriodCount
            plannedCount = inPeriod > 0 ? inPeriod : overview.activeCount
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Category limits

    private(set) var categoryLimits: [CategoryLimitStatus] = []
    /// Every category the user could put a limit on, for the editor sheet.
    private(set) var limitableCategories: [Category] = []

    func loadCategoryLimits() async {
        guard let getCategoryLimitsUseCase else { return }
        do {
            categoryLimits = try await getCategoryLimitsUseCase.execute()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadLimitableCategories(from repository: any CategoryRepository) async {
        do {
            limitableCategories = try await repository.getActiveCategories()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setLimit(_ limit: CategoryLimit?, forCategoryNamed name: String) async {
        do {
            try await setCategoryLimitUseCase?.execute(categoryNamed: name, limit: limit)
            await loadCategoryLimits()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Savings pockets

    private(set) var savingsPreferences: SavingsPreferences = .default
    private(set) var pocketStatuses: [SavingsPocketStatus] = []
    /// What moved in and out of pockets during the period on screen.
    private(set) var pocketFlow: PocketFlow?

    func loadSavings() async {
        savingsPreferences = preferencesRepository?.getSavingsPreferences() ?? .default

        guard let pocketRepository else {
            pocketStatuses = []
            pocketFlow = nil
            return
        }

        do {
            try await syncGoalPocketUseCase?.execute(updated: savingsPreferences)
            let pockets = try await pocketRepository.getSavingsPockets()
            // Balances are lifetime, not per period: a pocket holds what has
            // ever been put in it.
            let allTransactions = try await transactionRepository.getAllTransactions()
            pocketStatuses = SavingsPocketCalculator.statuses(of: pockets, in: allTransactions)
            pocketFlow = SavingsPocketCalculator.flow(
                in: displayedPeriod.map { period in
                    allTransactions.filter { $0.periodId == period.id }
                } ?? []
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deposit(_ amount: Decimal, into pocket: SavingsPocket) async {
        await recordEntry { try await self.recordPocketEntryUseCase?.deposit(amount, into: pocket) }
    }

    func withdraw(_ amount: Decimal, from pocket: SavingsPocket) async {
        await recordEntry { try await self.recordPocketEntryUseCase?.withdraw(amount, from: pocket) }
    }

    private func recordEntry(_ action: () async throws -> Void) async {
        do {
            try await action()
            await load(periodId: displayedPeriod?.id)
            await loadSavings()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func load(periodId: UUID? = nil) async {
        // Coming back from another screen refreshes in place, so the list
        // keeps its scroll position.
        isLoading = displayedPeriod == nil
        do {
            let period: PeriodKey?
            if let periodId {
                period = try await getPeriodUseCase.execute(id: periodId)
            } else {
                period = try await getCurrentPeriodUseCase.execute()
            }
            displayedPeriod = period
            if let period {
                analytics = try await getPeriodAnalyticsUseCase.execute(periodId: period.id)
            } else {
                analytics = .empty
            }

            // Only the active period (periodId == nil means "load whatever's
            // active") should drive the widget — browsing a past period here
            // shouldn't overwrite it with stale history.
            if periodId == nil {
                SpendingHeatmapSnapshotWriter.refresh(period: period, expenses: analytics.expenses)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private var currencySymbol: String {
        Currency.find(byCode: displayedPeriod?.currency ?? "")?.symbol ?? "$"
    }

    func formattedAmount(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return "\(currencySymbol)\(formatter.string(from: amount as NSDecimalNumber) ?? "0.00")"
    }

    func formattedDay(_ date: Date) -> String {
        Self.dayFormatter.string(from: date)
    }

    func formattedDate(_ date: Date) -> String {
        Self.transactionDateFormatter.string(from: date)
    }

    func percentageLabel(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    var dailyTrendValues: [Double] {
        analytics.dailyTotals.map { NSDecimalNumber(decimal: $0.amount).doubleValue }
    }

    var transactionTrendValues: [Double] {
        analytics.transactionAmounts.map { NSDecimalNumber(decimal: $0).doubleValue }
    }

    var dailyAverageSpent: String {
        guard let period = displayedPeriod else { return formattedAmount(0) }

        let calendar = Calendar.current
        let start = calendar.startOfDay(for: period.startDate)
        let today = calendar.startOfDay(for: Date())
        let latestElapsedDay = min(today, calendar.startOfDay(for: period.effectiveEndDate))

        let daysElapsed = (calendar.dateComponents([.day], from: start, to: latestElapsedDay).day ?? 0) + 1
        let divisor = max(1, min(daysElapsed, period.daysInPeriod))

        return formattedAmount(analytics.totalSpent / Decimal(divisor))
    }

    /// Running total of spend, one point per day elapsed so far in the
    /// period — stops at today rather than running out to the period's
    /// (possibly still-future) end date.
    private var cumulativeBuckets: [(date: Date, total: Decimal)] {
        guard let period = displayedPeriod, !analytics.dailyTotals.isEmpty else { return [] }

        let calendar = Calendar.current
        let amountByDay = Dictionary(uniqueKeysWithValues: analytics.dailyTotals.map {
            (calendar.startOfDay(for: $0.date), $0.amount)
        })

        let start = calendar.startOfDay(for: period.startDate)
        let end = min(calendar.startOfDay(for: Date()), calendar.startOfDay(for: period.effectiveEndDate))

        var buckets: [(Date, Decimal)] = []
        var runningTotal: Decimal = 0
        var cursor = start
        while cursor <= end {
            runningTotal += amountByDay[cursor] ?? 0
            buckets.append((cursor, runningTotal))
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? end.addingTimeInterval(1)
        }
        return buckets
    }

    var totalTrendPoints: [CumulativeSpendPoint] {
        cumulativeBuckets.map { CumulativeSpendPoint(date: $0.date, total: NSDecimalNumber(decimal: $0.total).doubleValue) }
    }

    var totalTrendStartLabel: String {
        cumulativeBuckets.first.map { formattedDay($0.date) } ?? ""
    }

    var totalTrendEndLabel: String {
        cumulativeBuckets.last.map { formattedDay($0.date) } ?? ""
    }

    var totalTrendPeakLabel: String {
        formattedAmount(cumulativeBuckets.map(\.total).max() ?? 0)
    }

    var idealSavings: Decimal {
        (displayedPeriod?.totalBudget ?? 0) * Decimal(savingsPreferences.savingsPct) / 100
    }

    var actualSavings: Decimal {
        max(0, (displayedPeriod?.totalBudget ?? 0) - analytics.totalSpent)
    }

    var savingsAchievementRatio: Double {
        guard idealSavings > 0 else { return 0 }
        return NSDecimalNumber(decimal: actualSavings / idealSavings).doubleValue
    }

    var savingsGoalMet: Bool {
        savingsAchievementRatio >= 1
    }

    var savingsPercentageLabel: String {
        "\(Int((savingsAchievementRatio * 100).rounded()))%"
    }

    /// How many periods the projection runs over: the goal's own horizon when
    /// there is one, and otherwise the plain six-period example.
    var projectionPeriods: Int {
        savingsPreferences.savingsGoalMonths.flatMap { $0 > 0 ? $0 : nil } ?? 6
    }

    /// What to put aside each period. A goal says it outright; without one it
    /// is just the configured share of the budget.
    var perPeriodSavingsTarget: Decimal {
        savingsPreferences.projectedPerPeriod() ?? idealSavings
    }

    var projectionText: String {
        let projected = perPeriodSavingsTarget * Decimal(projectionPeriods)
        return "\(formattedAmount(perPeriodSavingsTarget)) \u{00D7} \(projectionPeriods) = \(formattedAmount(projected))"
    }

    var hasRecurringPayments: Bool {
        analytics.recurringSpent > 0
    }

    private func budgetShareLabel(_ amount: Decimal) -> String {
        guard let budget = displayedPeriod?.totalBudget, budget > 0 else { return "0%" }
        let percent = NSDecimalNumber(decimal: amount / budget * 100).doubleValue
        return "\(formattedAmount(amount)) (\(Int(percent.rounded()))%)"
    }

    var recurringSpendLabel: String { budgetShareLabel(analytics.recurringSpent) }
    var oneTimeSpendLabel: String { budgetShareLabel(analytics.oneTimeSpent) }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return formatter
    }()

    private static let transactionDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMMM"
        return formatter
    }()
}
