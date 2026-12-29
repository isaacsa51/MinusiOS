//
//  BudgetPeriodViewModel.swift
//  minus
//

import SwiftUI

@MainActor
@Observable
class BudgetPeriodViewModel {
    var activePeriod: PeriodKey?
    var isLoading = true
    var showNewBudgetSheet = false
    var errorMessage: String?
    var formBudgetAmount = ""
    var formStartDate = Date()
    var formEndDate = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
    var formCurrency: Currency = Currency.all.first { $0.code == "MXN" } ?? Currency.all[0]
    /// An open budget takes only a total and a start date — no end, no
    /// duration — and keeps running until the user replaces it.
    var formIsOpenPeriod = false
    var formRemainingStrategy: RemainingBudgetStrategy = .SPLIT_EQUALLY
    var formDailyBudgetMode: DailyBudgetMode = .DYNAMIC
    /// 0 = amount, dates and currency. 1 = budget behaviour.
    var formStep: Int = 0

    var showCarryOverPrompt = false
    private(set) var pendingCarryOverAmount: Decimal = 0
    private var pendingSettings: BudgetSettings?

    private(set) var carryOverPreview: PendingCarryOver?
    /// The most recent period, whatever its state — the source for the
    /// "Previous values" shortcut on step one.
    private(set) var previousPeriod: PeriodKey?

    /// What the user last picked in the split picker. Read `selectedSplitMode`
    /// instead — an open budget overrides it.
    private(set) var storedSplitMode: BudgetPeriod = .daily

    /// The window the pill shows. An open budget has no picker and always
    /// shows its balance, so a choice persisted while a fixed period was
    /// active is ignored — the same rule as Android's `resolveViewPeriod`.
    var selectedSplitMode: BudgetPeriod {
        if activePeriod?.periodType == .open { return .open }
        let available = availableSplitModes
        // A window the current period can't split into would read the same as
        // the whole period, so a choice persisted while a longer period was
        // active falls back to the longest window that still fits.
        return available.contains(storedSplitMode) ? storedSplitMode : (available.first ?? .daily)
    }

    /// The windows the picker offers for the active period. Without a period
    /// there is nothing to split, so only `daily` is left standing.
    var availableSplitModes: [BudgetPeriod] {
        guard let period = activePeriod, period.periodType != .open else { return [.daily] }
        return BudgetPeriod.windows(forDays: max(1, period.daysInPeriod))
    }
    private(set) var spentInSplit: Decimal = 0
    private(set) var spentInPeriod: Decimal = 0
    private var spentBeforeToday: Decimal = 0

    /// Recurring charges due later in this period, set aside from the spendable
    /// pool. Always `.empty` while the preference is off.
    private(set) var reservedCharges: ReservedChargesBreakdown = .empty

    /// Today's allowance, resolved through the period's `DailyBudgetMode`.
    private(set) var dailyBreakdown: DailyBudgetBreakdown = .zero
    private var spentByDay: [Date: Decimal] = [:]

    /// Money in and money out this period, kept apart: `spentInPeriod` is the
    /// net of the two.
    private(set) var periodIncome: PeriodFlow = .zero
    private(set) var periodExpenses: PeriodFlow = .zero

    var periodIncomeAmount: String { signedAmount(periodIncome.total, sign: "+") }
    var periodExpensesAmount: String { signedAmount(periodExpenses.total, sign: "\u{2212}") }

    private func signedAmount(_ amount: Decimal, sign: String) -> String {
        amount == 0 ? formattedCurrency(0) : sign + formattedCurrency(amount)
    }

    private let getCurrentPeriodUseCase: GetCurrentPeriodIdIUseCase
    private let createBudgetPeriodUseCase: CreateBudgetPeriodUseCase
    private let updateBudgetPeriodUseCase: UpdateBudgetPeriodUseCase
    private let finishPeriodEarlyUseCase: FinishPeriodEarlyUseCase
    private let calculateReservedChargesUseCase: CalculateReservedChargesUseCase
    private let periodRepository: PeriodRepository
    private let transactionRepository: TransactionRepository
    private let splitModePreferenceRepository: SplitModePreferenceRepository
    private let reservedChargesPreferenceRepository: ReservedChargesPreferenceRepository
    // deinit runs nonisolated even on a @MainActor class, so these tokens — plain opaque
    // handles that are safe to read/remove from any thread — can't be MainActor-isolated.
    // The compiler suggests plain `nonisolated` here, but @Observable rewrites these into
    // accessors and rejects it: "cannot be applied to mutable stored properties".
    nonisolated(unsafe) private var splitModeObserverToken: NSObjectProtocol?
    nonisolated(unsafe) private var reservedChargesObserverToken: NSObjectProtocol?

    init(
        periodRepo: PeriodRepository,
        transactionRepo: TransactionRepository,
        occurrenceRepo: RecurrentOccurrenceRepository,
        splitModePreferenceRepo: SplitModePreferenceRepository,
        reservedChargesPreferenceRepo: ReservedChargesPreferenceRepository
    ) {
        self.getCurrentPeriodUseCase = GetCurrentPeriodIdIUseCase(repository: periodRepo)
        self.createBudgetPeriodUseCase = CreateBudgetPeriodUseCase(repository: periodRepo, transactionRepository: transactionRepo)
        self.updateBudgetPeriodUseCase = UpdateBudgetPeriodUseCase(repository: periodRepo)
        self.finishPeriodEarlyUseCase = FinishPeriodEarlyUseCase(repository: periodRepo)
        self.calculateReservedChargesUseCase = CalculateReservedChargesUseCase(
            transactionRepository: transactionRepo,
            occurrenceRepository: occurrenceRepo
        )
        self.periodRepository = periodRepo
        self.transactionRepository = transactionRepo
        self.splitModePreferenceRepository = splitModePreferenceRepo
        self.reservedChargesPreferenceRepository = reservedChargesPreferenceRepo
        if let saved = splitModePreferenceRepo.getSelectedSplitMode() {
            self.storedSplitMode = saved
        }
        observeSplitModeChanges()
        observeReservedChargesChanges()
    }

    deinit {
        for token in [splitModeObserverToken, reservedChargesObserverToken] {
            guard let token else { continue }
            NotificationCenter.default.removeObserver(token)
        }
    }

    // Picks up selectedSplitMode changes written from elsewhere (e.g. a CSV import) while this
    // view model is already alive, since it's a plain var read once at init.
    private func observeSplitModeChanges() {
        splitModeObserverToken = NotificationCenter.default.addObserver(
            forName: .splitModeDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      let mode = self.splitModePreferenceRepository.getSelectedSplitMode(),
                      mode != self.storedSplitMode
                else { return }
                self.storedSplitMode = mode
                await self.loadSpending()
            }
        }
    }

    // The toggle lives in Settings, which writes through its own repository
    // instance — without this the pill would keep showing the old daily amount
    // until the editor's `.task` happened to run again.
    private func observeReservedChargesChanges() {
        reservedChargesObserverToken = NotificationCenter.default.addObserver(
            forName: .reserveUpcomingChargesDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.loadSpending()
            }
        }
    }


    var pillTitle: String {
        guard activePeriod != nil else { return String(localized: "No budget") }
        if isExceeded { return String(localized: "Budget exceeded") }
        switch selectedSplitMode {
        case .daily: return String(localized: "For today")
        case .weekly: return String(localized: "This week")
        case .biweekly: return String(localized: "This biweekly period")
        case .monthly: return String(localized: "This month")
        case .open: return String(localized: "Balance")
        }
    }

    var splitBudget: Decimal {
        splitAmount(for: selectedSplitMode)
    }

    func splitAmount(for mode: BudgetPeriod) -> Decimal {
        guard let period = activePeriod else { return 0 }
        // An open budget is one balance: nothing is divided by days, so the
        // stored daily mode and the day-one lump don't apply.
        if period.periodType == .open { return openPool(of: period) }
        var rounded = Decimal()
        var mutable = period.splitAmount(
            for: mode,
            dailyRate: dailyBreakdown.baseDaily,
            carriedIn: dailyBreakdown.carriedIn
        )
        NSDecimalRound(&rounded, &mutable, 2, .plain)
        return rounded
    }

    private func openPool(of period: PeriodKey) -> Decimal {
        period.totalBudget - reservedCharges.total
    }

    /// `ASK_ME` only: surplus from earlier days the user still has to rule on.
    var pendingSurplus: Decimal { dailyBreakdown.pendingSurplus }

    var hasPendingSurplusDecision: Bool {
        activePeriod?.dailyMode == .ASK_ME && pendingSurplus > 0
    }

    var pendingSurplusAmount: String { formattedCurrency(pendingSurplus) }

    /// Applies one choice to every day still awaiting it, then reloads.
    func decidePendingSurplus(_ decision: DailySurplusDecision) async {
        guard let period = activePeriod, !dailyBreakdown.undecidedDays.isEmpty else { return }

        let updated = DailyBudgetCalculator.decisions(
            applying: decision,
            to: dailyBreakdown.undecidedDays,
            existing: period.surplusDecisions
        )
        let revised = PeriodKey(
            id: period.id,
            startDate: period.startDate,
            endDate: period.endDate,
            mappingNode: period.mappingNode,
            totalBudget: period.totalBudget,
            currency: period.currency,
            remainingStrategy: period.remainingStrategy,
            periodType: period.periodType,
            daysInPeriod: period.daysInPeriod,
            carryOverAmount: period.carryOverAmount,
            externalId: period.externalId,
            dailyMode: period.dailyMode,
            surplusDecisions: updated
        )

        do {
            try await periodRepository.save(period: revised)
            activePeriod = revised
            await loadSpending()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func recalculateDailyBreakdown() {
        guard let period = activePeriod, period.periodType != .open else {
            dailyBreakdown = .zero
            return
        }
        dailyBreakdown = DailyBudgetCalculator.breakdown(
            period: period,
            reserved: reservedCharges.total,
            spentByDay: spentByDay
        )
    }

    private var daysElapsedInPeriod: Int {
        guard let period = activePeriod else { return 0 }
        let calendar = Calendar.current
        return max(0, calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: period.startDate),
            to: calendar.startOfDay(for: Date())
        ).day ?? 0)
    }

    private var remainingDaysInPeriod: Int {
        guard let period = activePeriod else { return 1 }
        return max(1, period.daysInPeriod - daysElapsedInPeriod)
    }

    /// What's actually divisible: the budget, less the lump held back for day
    /// one, less anything set aside for charges still to come. `DYNAMIC` also
    /// nets off what's already been spent; the other modes account for that
    /// day by day instead.
    private var freeToSpendPool: Decimal {
        guard let period = activePeriod else { return 0 }
        let pool = (period.totalBudget - period.carryOverAmount) - reservedCharges.total
        return period.dailyMode == .DYNAMIC ? pool - spentBeforeToday : pool
    }

    var pillAmount: String {
        guard activePeriod != nil else { return "$0" }
        let symbol = Currency.find(byCode: activePeriod!.currency)?.symbol ?? "$"
        let remaining = splitBudget - spentInSplit
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return "\(symbol)\(formatter.string(from: remaining as NSDecimalNumber) ?? "0.00")"
    }

    var spendingProgress: Double {
        guard splitBudget > 0 else { return 1.0 }
        return NSDecimalNumber(decimal: spentInSplit / splitBudget).doubleValue
    }

    var isExceeded: Bool {
        splitBudget <= 0 || spendingProgress >= 1.0
    }

    var pillColor: Color {
        guard activePeriod != nil else { return Color.minus.textSecondary }
        return Color.spendingHeat(spendingProgress)
    }

    var periodSpendingProgress: Double {
        guard let period = activePeriod, period.totalBudget > 0 else { return 0 }
        return NSDecimalNumber(decimal: spentInPeriod / period.totalBudget).doubleValue
    }

    var periodAvailablePercentage: Int {
        let available = 1 - min(max(periodSpendingProgress, 0), 1)
        return Int((available * 100).rounded())
    }

    var periodSpentAmount: String {
        guard let period = activePeriod else { return "$0.00" }
        let symbol = Currency.find(byCode: period.currency)?.symbol ?? "$"
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return "\(symbol)\(formatter.string(from: spentInPeriod as NSDecimalNumber) ?? "0.00")"
    }

    var periodTotalBudgetAmount: String {
        guard let period = activePeriod else { return "$0" }
        let symbol = Currency.find(byCode: period.currency)?.symbol ?? "$"
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 0
        return "\(symbol)\(formatter.string(from: period.totalBudget as NSDecimalNumber) ?? "0")"
    }

    var periodPillColor: Color {
        guard activePeriod != nil else { return Color.minus.textSecondary }
        return Color.spendingHeat(periodSpendingProgress)
    }

    /// One display row per recurring charge held back this period. Empty while
    /// the preference is off, which is also what hides the section in the UI.
    var reservedChargeRows: [ReservedChargeRow] {
        reservedCharges.charges.map {
            ReservedChargeRow(id: $0.id, name: $0.name, amount: formattedCurrency($0.amount))
        }
    }

    var reservedChargesTotalAmount: String {
        formattedCurrency(reservedCharges.total)
    }

    var budgetFormula: BudgetFormulaBreakdown? {
        guard let period = activePeriod else { return nil }
        if period.periodType == .open { return openBudgetFormula(for: period) }

        let rate = dailyBreakdown.baseDaily
        let carriedIn = dailyBreakdown.carriedIn
        let windowDays = period.windowDays(for: selectedSplitMode)
        let dayOneBonus = period.isFirstWindow(for: selectedSplitMode) ? period.carryOverAmount : 0
        let remaining = splitBudget - spentInSplit
        // Only DYNAMIC re-divides what's left; the others always divide the
        // whole pool across the whole period.
        let isRebalanced = period.dailyMode == .DYNAMIC
        let divisorDays = isRebalanced ? remainingDaysInPeriod : max(1, period.daysInPeriod)

        var poolLines = [
            BudgetFormulaLine(
                label: String(localized: "Total budget"),
                amount: formattedCurrency(period.totalBudget)
            )
        ]
        if period.carryOverAmount > 0 {
            poolLines.append(BudgetFormulaLine(
                label: String(localized: "Held back for day one"),
                amount: formattedCurrency(period.carryOverAmount),
                sign: .minus
            ))
        }
        if isRebalanced, spentBeforeToday != 0 {
            poolLines.append(BudgetFormulaLine(
                label: String(localized: "Spent before today"),
                amount: formattedCurrency(abs(spentBeforeToday)),
                // Net income before today adds to the pool instead of draining it.
                sign: spentBeforeToday > 0 ? .minus : .plus
            ))
        }
        if reservedCharges.total > 0 {
            poolLines.append(BudgetFormulaLine(
                label: String(localized: "Set aside for upcoming charges"),
                amount: reservedChargesTotalAmount,
                sign: .minus
            ))
        }
        poolLines.append(BudgetFormulaLine(
            label: String(localized: "Free to spend"),
            amount: formattedCurrency(freeToSpendPool),
            sign: .equals
        ))

        var leftLines = [
            BudgetFormulaLine(
                label: splitWindowLabel(windowDays: windowDays),
                amount: formattedCurrency(splitBudget - dayOneBonus - carriedIn)
            )
        ]
        if carriedIn != 0 {
            leftLines.append(BudgetFormulaLine(
                label: carriedIn > 0
                    ? String(localized: "Saved from earlier days")
                    : String(localized: "Overspent on earlier days"),
                amount: formattedCurrency(abs(carriedIn)),
                sign: carriedIn > 0 ? .plus : .minus
            ))
        }
        if dayOneBonus > 0 {
            leftLines.append(BudgetFormulaLine(
                label: String(localized: "Carried over to day one"),
                amount: formattedCurrency(dayOneBonus),
                sign: .plus
            ))
        }
        if spentInSplit != 0 {
            leftLines.append(BudgetFormulaLine(
                label: String(localized: "What you spent"),
                amount: formattedCurrency(abs(spentInSplit)),
                sign: spentInSplit > 0 ? .minus : .plus
            ))
        }
        leftLines.append(BudgetFormulaLine(
            label: String(localized: "Total"),
            amount: formattedCurrency(remaining),
            sign: .equals
        ))

        let days = divisorDays
        return BudgetFormulaBreakdown(
            subtitle: "\(period.dailyMode.displayTitle) · \(selectedSplitMode.displayTitle)",
            poolLines: poolLines,
            fractionTitle: isRebalanced
                ? String(localized: "Spread across the days left")
                : String(localized: "Split across every day of the period"),
            numerator: formattedCurrency(freeToSpendPool),
            denominator: days == 1 ? String(localized: "1 day") : String(localized: "\(days) days"),
            dailyRate: formattedCurrency(rounded(rate)),
            reservedCharges: reservedChargeRows,
            reservedTotal: reservedChargesTotalAmount,
            leftLines: leftLines,
            total: formattedCurrency(remaining),
            shortfallNote: remaining < 0 ? shortfallNote : nil
        )
    }

    /// The balance ledger: what went in, less what was spent. No daily share.
    private func openBudgetFormula(for period: PeriodKey) -> BudgetFormulaBreakdown {
        let pool = openPool(of: period)
        let remaining = pool - spentInSplit

        var poolLines = [
            BudgetFormulaLine(
                label: String(localized: "Total budget"),
                amount: formattedCurrency(period.totalBudget)
            )
        ]
        if reservedCharges.total > 0 {
            poolLines.append(BudgetFormulaLine(
                label: String(localized: "Set aside for upcoming charges"),
                amount: reservedChargesTotalAmount,
                sign: .minus
            ))
        }
        poolLines.append(BudgetFormulaLine(
            label: String(localized: "Free to spend"),
            amount: formattedCurrency(pool),
            sign: .equals
        ))

        var leftLines = [
            BudgetFormulaLine(
                label: String(localized: "Budget available"),
                amount: formattedCurrency(pool)
            )
        ]
        if spentInSplit != 0 {
            leftLines.append(BudgetFormulaLine(
                label: String(localized: "What you spent"),
                amount: formattedCurrency(abs(spentInSplit)),
                sign: spentInSplit > 0 ? .minus : .plus
            ))
        }
        leftLines.append(BudgetFormulaLine(
            label: String(localized: "Total"),
            amount: formattedCurrency(remaining),
            sign: .equals
        ))

        return BudgetFormulaBreakdown(
            subtitle: String(localized: "Open budget"),
            poolLines: poolLines,
            fractionTitle: nil,
            numerator: "",
            denominator: "",
            dailyRate: "",
            reservedCharges: reservedChargeRows,
            reservedTotal: reservedChargesTotalAmount,
            leftLines: leftLines,
            total: formattedCurrency(remaining),
            shortfallNote: remaining < 0
                ? (pool < 0 ? String(localized: "Charges still due outrun what's left in this period.")
                            : String(localized: "You've spent more than this allowance."))
                : nil
        )
    }

    private func splitWindowLabel(windowDays: Int) -> String {
        switch selectedSplitMode {
        case .daily: return String(localized: "Budget for today")
        case .weekly: return String(localized: "Budget for this week (\(windowDays) days)")
        case .biweekly: return String(localized: "Budget for these two weeks (\(windowDays) days)")
        case .monthly: return String(localized: "Budget for this period (\(windowDays) days)")
        case .open: return String(localized: "Budget available")
        }
    }

    private var shortfallNote: String {
        if reservedCharges.total > 0, freeToSpendPool < 0 {
            return String(localized: "Charges still due outrun what's left in this period.")
        }
        return String(localized: "You've spent more than this allowance.")
    }

    private func rounded(_ value: Decimal) -> Decimal {
        var result = Decimal()
        var mutable = value
        NSDecimalRound(&result, &mutable, 2, .plain)
        return result
    }

    private func formattedCurrency(_ amount: Decimal) -> String {
        let symbol = activePeriod.flatMap { Currency.find(byCode: $0.currency)?.symbol } ?? "$"
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return "\(symbol)\(formatter.string(from: amount as NSDecimalNumber) ?? "0.00")"
    }

    func checkActivePeriod() async {
        isLoading = true
        do {
            activePeriod = try await getCurrentPeriodUseCase.execute()
            if activePeriod == nil {
                showNewBudgetSheet = true
            } else {
                await loadSpending()
            }
            await refreshCarryOverPreview()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func refreshCarryOverPreview() async {
        carryOverPreview = try? await createBudgetPeriodUseCase.previewCarryOver()
        previousPeriod = try? await periodRepository.getAllPeriods().first
    }

    /// Number of days the form currently spans, inclusive of both ends. An
    /// open budget has no span yet: it starts at one day and grows with its
    /// horizon.
    var formDurationDays: Int {
        guard !formIsOpenPeriod else { return 1 }
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: formStartDate),
            to: calendar.startOfDay(for: formEndDate)
        ).day ?? 0
        return max(1, days + 1)
    }

    /// Always "1,234.50", whatever the locale: that is the only shape
    /// `CurrencyInputFormatter` reads back, and "10.000,00" would become 10.
    private func formAmountText(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: amount as NSDecimalNumber) ?? ""
    }

    /// Reuses the last period's amount, length, currency and behaviour, running
    /// from today rather than repeating its old dates.
    func applyPreviousValues() {
        guard let previous = previousPeriod else { return }

        formBudgetAmount = formAmountText(previous.totalBudget)

        let today = Calendar.current.startOfDay(for: Date())
        formStartDate = today
        formEndDate = Calendar.current.date(
            byAdding: .day, value: max(1, previous.daysInPeriod) - 1, to: today
        ) ?? today

        formIsOpenPeriod = previous.periodType == .open
        formCurrency = Currency.find(byCode: previous.currency) ?? formCurrency
        formRemainingStrategy = previous.remainingStrategy
        formDailyBudgetMode = previous.dailyMode
    }

    func loadSpending() async {
        guard let period = activePeriod else { return }
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? Date()

        let windowStart: Date
        switch selectedSplitMode {
        case .daily:
            windowStart = startOfToday
        case .weekly:
            windowStart = calendar.date(byAdding: .day, value: -6, to: startOfToday) ?? startOfToday
        case .biweekly:
            windowStart = calendar.date(byAdding: .day, value: -13, to: startOfToday) ?? startOfToday
        // Both span the whole period, so spending is counted from its start.
        case .monthly, .open:
            windowStart = period.startDate
        }

        let effectiveStart = max(windowStart, period.startDate)

        do {
            let transactions = try await transactionRepository.getTransactions(
                between: effectiveStart, and: endOfToday
            )
            let periodTransactions = transactions.filter { $0.periodId == period.id && !$0.isDeleted }
            spentInSplit = periodTransactions.reduce(Decimal.zero) { total, tx in
                tx.isIncome ? total - tx.amount : total + tx.amount
            }

            let allPeriodTransactions = try await transactionRepository.getTransactions(forPeriod: period.id)
            spentInPeriod = allPeriodTransactions.reduce(Decimal.zero) { total, tx in
                tx.isIncome ? total - tx.amount : total + tx.amount
            }
            spentBeforeToday = allPeriodTransactions
                .filter { $0.createdAt < startOfToday }
                .reduce(Decimal.zero) { total, tx in
                    tx.isIncome ? total - tx.amount : total + tx.amount
                }

            periodIncome = PeriodFlow(
                transactions: allPeriodTransactions.filter(\.isIncome), calendar: calendar
            )
            periodExpenses = PeriodFlow(
                transactions: allPeriodTransactions.filter { !$0.isIncome }, calendar: calendar
            )

            spentByDay = Dictionary(grouping: allPeriodTransactions) {
                calendar.startOfDay(for: $0.createdAt)
            }
            .mapValues { txs in
                txs.reduce(Decimal.zero) { total, tx in
                    tx.isIncome ? total - tx.amount : total + tx.amount
                }
            }

            if reservedChargesPreferenceRepository.isReserveUpcomingChargesEnabled() {
                reservedCharges = try await calculateReservedChargesUseCase.execute(period: period)
            } else {
                reservedCharges = .empty
            }

            // Last: it reads both the reserve and the per-day spend above.
            recalculateDailyBreakdown()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateSplitMode(_ mode: BudgetPeriod) {
        storedSplitMode = mode
        splitModePreferenceRepository.setSelectedSplitMode(mode)
        Task { await loadSpending() }
    }

    /// The form as settings, or `nil` — with the error already raised — when
    /// the amount isn't usable.
    private func validatedFormSettings() -> BudgetSettings? {
        let rawAmount = CurrencyInputFormatter.stripFormatting(formBudgetAmount)
        guard let amount = Decimal(string: rawAmount), amount > 0 else {
            errorMessage = String(localized: "Enter a valid amount")
            // The amount field lives on step one, so send them back to it
            // rather than leaving Apply looking broken.
            formStep = 0
            return nil
        }

        return BudgetSettings(
            totalBudget: amount,
            period: formIsOpenPeriod ? .open : .monthly,
            startDate: formStartDate,
            endDate: formIsOpenPeriod ? nil : formEndDate,
            currency: formCurrency.code,
            daysInPeriod: formDurationDays,
            // The behaviour step is skipped for an open budget, so nothing left
            // over in the form may slip through. Its leftover still matters
            // once the next budget starts: ask then, as it was never chosen.
            remainingBudgetStrategy: formIsOpenPeriod ? .ASK_ALWAYS : formRemainingStrategy,
            dailyBudgetMode: formIsOpenPeriod ? .DYNAMIC : formDailyBudgetMode
        )
    }

    /// Saves the form over the active period. Going through `applyNewBudget`
    /// instead would close the period and carry its unspent money into the
    /// replacement, doubling the budget.
    func applyBudgetEdits() async {
        guard let period = activePeriod, let settings = validatedFormSettings() else { return }

        do {
            activePeriod = try await updateBudgetPeriodUseCase.execute(period: period, settings: settings)
            await loadSpending()
            formStep = 0
            await refreshCarryOverPreview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applyNewBudget() async {
        guard let settings = validatedFormSettings() else { return }

        do {
            if let pending = try await createBudgetPeriodUseCase.previewCarryOver(), pending.strategy == .ASK_ALWAYS {
                pendingSettings = settings
                pendingCarryOverAmount = pending.amount
                showCarryOverPrompt = true
                return
            }
            activePeriod = try await createBudgetPeriodUseCase.execute(settings: settings)
            // The daily allowance is derived from the loaded spending; without
            // this the pill reads as exceeded until something else reloads it.
            await loadSpending()
            showNewBudgetSheet = false
            formStep = 0
            await refreshCarryOverPreview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func confirmCarryOver(include: Bool) async {
        guard let settings = pendingSettings else { return }
        showCarryOverPrompt = false
        pendingSettings = nil

        do {
            activePeriod = try await createBudgetPeriodUseCase.execute(settings: settings, carryOverDecision: include)
            // The daily allowance is derived from the loaded spending; without
            // this the pill reads as exceeded until something else reloads it.
            await loadSpending()
            showNewBudgetSheet = false
            formStep = 0
            await refreshCarryOverPreview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func finishPeriodEarly() async {
        do {
            try await finishPeriodEarlyUseCase.execute()
            activePeriod = nil
            resetForm()
            showNewBudgetSheet = true
            await refreshCarryOverPreview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resetForm() {
        formBudgetAmount = ""
        formStartDate = Date()
        formEndDate = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
        formCurrency = Currency.all.first { $0.code == "MXN" } ?? Currency.all[0]
        formIsOpenPeriod = false
        formRemainingStrategy = .SPLIT_EQUALLY
        formDailyBudgetMode = .DYNAMIC
        formStep = 0
    }

    func populateFormFromActivePeriod() {
        guard let period = activePeriod else { return }
        formBudgetAmount = formAmountText(period.totalBudget)
        formStartDate = period.startDate
        formIsOpenPeriod = period.periodType == .open
        formEndDate = period.effectiveEndDate
        formCurrency = Currency.find(byCode: period.currency) ?? Currency.all[0]
        formRemainingStrategy = period.remainingStrategy
        formDailyBudgetMode = period.dailyMode
        formStep = 0
    }
}

/// One direction of a period's money: its total, and the days around its
/// biggest one for the card's graph.
struct PeriodFlow: Equatable {
    let total: Decimal
    /// Daily totals centred on the biggest day. Empty when nothing moved, which
    /// leaves the card without a graph.
    let trend: [Double]
    let peakIndex: Int?

    static let zero = PeriodFlow(transactions: [])

    init(transactions: [Transaction], calendar: Calendar = .current) {
        total = transactions.reduce(Decimal.zero) { $0 + $1.amount }

        let byDay = Dictionary(grouping: transactions) { calendar.startOfDay(for: $0.createdAt) }
            .mapValues { $0.reduce(Decimal.zero) { $0 + $1.amount } }
        // The later day wins a tie, so the graph doesn't change between loads.
        guard let peak = byDay.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key else {
            trend = []
            peakIndex = nil
            return
        }

        // Matches the days `TrendGraphBackground` draws on each side.
        let radius = 3
        trend = (-radius...radius).map { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: peak) ?? peak
            return NSDecimalNumber(decimal: byDay[day] ?? 0).doubleValue
        }
        peakIndex = radius
    }
}

/// `ReservedCharge` flattened for display: ForEach needs an Identifiable
/// element, and key paths can't address tuple members.
struct ReservedChargeRow: Identifiable {
    let id: UUID
    let name: String
    let amount: String
}
