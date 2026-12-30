//
//  AnalyticsView.swift
//  minus
//

import SwiftUI

struct AnalyticsView: View {
    @Environment(NavigationRouter.self) private var router
    @Environment(\.dependencies) private var dependencies
    @State private var viewModel: AnalyticsViewModel?
    @State private var graphMode: GraphMode = .trend
    @State private var timeRangeMode: TimeRangeMode = .total
    @State private var pageIndex = 0
    @State private var pocketBeingEdited: SavingsPocket?
    @State private var isEditingLimits = false

    var periodId: UUID? = nil

    private enum GraphMode: String, CaseIterable {
        case trend = "Trend"
        case categories = "Categories"
    }

    private typealias TimeRangeMode = AnalyticsViewModel.TimeRangeMode

    var body: some View {
        Group {
            if let viewModel {
                content(for: viewModel)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.minus.background.ignoresSafeArea())
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    router.navigate(to: .pastPeriods)
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .accessibilityLabel("Past budget periods")
            }
        }
        .task {
            let vm = viewModel ?? AnalyticsViewModel(
                periodRepo: dependencies.periodRepository,
                transactionRepo: dependencies.transactionRepository,
                pocketRepo: dependencies.savingsPocketRepository,
                savingsPreferencesRepo: dependencies.savingsPreferencesRepository,
                categoryRepo: dependencies.categoryRepository,
                occurrenceRepo: dependencies.recurrentOccurrenceRepository
            )
            viewModel = vm
            await vm.loadPlanned()
            await vm.load(periodId: periodId)
            await vm.loadSavings()
            await vm.loadCategoryLimits()
            await vm.loadLimitableCategories(from: dependencies.categoryRepository)
        }
        .sheet(item: $pocketBeingEdited) { pocket in
            if let viewModel {
                PocketEntrySheet(pocket: pocket, viewModel: viewModel)
            }
        }
        .sheet(isPresented: $isEditingLimits) {
            if let viewModel {
                CategoryLimitsSheet(viewModel: viewModel)
            }
        }
    }

    private var navigationTitle: String {
        guard periodId != nil, let period = viewModel?.displayedPeriod else {
            return String(localized: "Analytics")
        }
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return "\(formatter.string(from: period.startDate)) – \(formatter.string(from: period.effectiveEndDate))"
    }

    @ViewBuilder
    private func content(for viewModel: AnalyticsViewModel) -> some View {
        if viewModel.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let period = viewModel.displayedPeriod, viewModel.analytics.transactionCount > 0 {
            ScrollView {
                VStack(spacing: 20) {
                    totalTrendCard(viewModel, period: period)

                    dailyAverageCard(viewModel)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        MinMaxSpentCard(
                            title: "Smallest Expense",
                            value: viewModel.analytics.minTransaction.map { viewModel.formattedAmount($0.amount) } ?? "--",
                            subtitle: viewModel.analytics.minTransaction.map { viewModel.formattedDate($0.createdAt) },
                            categoryLabel: viewModel.analytics.minTransaction?.categoryName,
                            trendValues: viewModel.transactionTrendValues,
                            highlightIndex: viewModel.analytics.minTransactionIndex,
                            tint: .spendingHeat(0),
                            textGradientEdge: .top
                        )
                        MinMaxSpentCard(
                            title: "Largest Expense",
                            value: viewModel.analytics.maxTransaction.map { viewModel.formattedAmount($0.amount) } ?? "--",
                            subtitle: viewModel.analytics.maxTransaction.map { viewModel.formattedDate($0.createdAt) },
                            categoryLabel: viewModel.analytics.maxTransaction?.categoryName,
                            trendValues: viewModel.transactionTrendValues,
                            highlightIndex: viewModel.analytics.maxTransactionIndex,
                            tint: .spendingHeat(1),
                            textGradientEdge: .bottom
                        )
                    }

                    plannedCard(viewModel)

                    SpendingHeatmapCalendar(period: period, dailyTotals: viewModel.analytics.dailyTotals)

                    HintTip(
                        icon: "hand.tap",
                        text: "Tap Trend or Categories above to switch what the graph shows, and the arrows to walk back through the period.",
                        storageKey: HintTipKey.analyticsGraph
                    )

                    categoryBreakdownCard(viewModel)

                    categoryLimitsCard(viewModel)

                    savingsRecommendationCard(viewModel)

                    savingsPocketsCard(viewModel)
                }
                .padding(20)
            }
        } else {
            VStack {
                plannedCard(viewModel)
                if viewModel.displayedPeriod == nil {
                    emptyState(message: periodId == nil ? "No active budget period yet." : "Budget period not found.")
                } else {
                    emptyState(message: "No spending recorded for this period yet.")
                }
            }
            .padding(20)
        }
    }

    /// The only way into the planned expenses, so it shows whenever there is
    /// one, even before anything has been spent. Past periods have nothing left
    /// to plan.
    @ViewBuilder
    private func plannedCard(_ viewModel: AnalyticsViewModel) -> some View {
        if periodId == nil, viewModel.plannedCount > 0 {
            SummaryLinkCard(
                value: "\(viewModel.plannedCount)",
                title: "Planned Expenses",
                tint: .categorical(at: 6)
            ) {
                router.navigate(to: .subscriptions)
            }
        }
    }

    private func totalTrendCard(_ viewModel: AnalyticsViewModel, period: PeriodKey) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Total Spent")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.minus.textSecondary)

                Text(viewModel.formattedAmount(viewModel.analytics.totalSpent))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.8)
                    .lineLimit(1)
                    .foregroundStyle(Color.minus.textPrimary)

                Text("\(viewModel.analytics.transactionCount) transactions this period")
                    .font(.caption)
                    .foregroundStyle(Color.minus.textSecondary)
            }

            graphModeTabs

            switch graphMode {
            case .trend:
                CumulativeSpendChart(
                    points: viewModel.totalTrendPoints,
                    startLabel: viewModel.totalTrendStartLabel,
                    endLabel: viewModel.totalTrendEndLabel,
                    peakLabel: viewModel.totalTrendPeakLabel
                )
            case .categories:
                categoryLegend(viewModel)
                categoriesGraph(viewModel, period: period)
                timeRangeModeButtons(viewModel, period: period)
                if timeRangeMode != .total {
                    timeRangeNavigator(viewModel, period: period)
                }
            }
        }
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.primary.opacity(0.12), radius: 10, x: 0, y: 5)
    }

    private var graphModeTabs: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(GraphMode.allCases, id: \.self) { mode in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { graphMode = mode }
                    } label: {
                        Text(LocalizedStringKey(mode.rawValue))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(graphMode == mode ? Color.minus.textPrimary : Color.minus.textSecondary)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }

            GeometryReader { geo in
                let tabWidth = geo.size.width / CGFloat(GraphMode.allCases.count)
                let index = CGFloat(GraphMode.allCases.firstIndex(of: graphMode) ?? 0)
                Rectangle()
                    .fill(Color.minus.primaryAction)
                    .frame(width: tabWidth, height: 2)
                    .offset(x: tabWidth * index)
            }
            .frame(height: 2)
        }
    }

    private func categoryLegend(_ viewModel: AnalyticsViewModel) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(Array(viewModel.categoryOrder.enumerated()), id: \.offset) { index, name in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.categorical(at: index))
                            .frame(width: 8, height: 8)
                        Text(name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.minus.textPrimary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private func categoryColors(_ viewModel: AnalyticsViewModel) -> [String: Color] {
        Dictionary(uniqueKeysWithValues: viewModel.categoryOrder.enumerated().map { ($1, Color.categorical(at: $0)) })
    }

    private func categoriesGraph(_ viewModel: AnalyticsViewModel, period: PeriodKey) -> some View {
        let data = viewModel.categoriesGraphData(mode: timeRangeMode, pageIndex: pageIndex, period: period)

        return StackedCategoriesGraph(
            buckets: data.buckets,
            categoryOrder: viewModel.categoryOrder,
            categoryColors: categoryColors(viewModel),
            today: data.today,
            axisUnit: data.axisUnit,
            xDomain: data.xDomain,
            amountFormatter: { viewModel.formattedAmount(Decimal($0)) }
        )
        .frame(height: 220)
    }

    private func timeRangeModeButtons(_ viewModel: AnalyticsViewModel, period: PeriodKey) -> some View {
        HStack(spacing: 8) {
            ForEach(TimeRangeMode.allCases, id: \.self) { mode in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        timeRangeMode = mode
                        pageIndex = viewModel.defaultPageIndex(for: mode, period: period)
                    }
                } label: {
                    Text(LocalizedStringKey(mode.rawValue))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(timeRangeMode == mode ? Color.minus.background : Color.minus.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(timeRangeMode == mode ? Color.minus.primaryAction : Color.minus.surfaceSecondary)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func timeRangeNavigator(_ viewModel: AnalyticsViewModel, period: PeriodKey) -> some View {
        let data = viewModel.timeRangeNavigatorData(mode: timeRangeMode, pageIndex: pageIndex, period: period)

        return HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { pageIndex = max(0, pageIndex - 1) }
            } label: {
                Image(systemName: "chevron.left")
                    .foregroundStyle(pageIndex > 0 ? Color.minus.textPrimary : Color.minus.textSecondary.opacity(0.4))
            }
            .disabled(pageIndex <= 0)

            Spacer()

            VStack(spacing: 2) {
                Text(data.label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.minus.textPrimary)
                Text("\(pageIndex + 1)/\(data.pageCount)")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.minus.textSecondary)
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { pageIndex = min(data.pageCount - 1, pageIndex + 1) }
            } label: {
                Image(systemName: "chevron.right")
                    .foregroundStyle(pageIndex < data.pageCount - 1 ? Color.minus.textPrimary : Color.minus.textSecondary.opacity(0.4))
            }
            .disabled(pageIndex >= data.pageCount - 1)
        }
    }

    private func dailyAverageCard(_ viewModel: AnalyticsViewModel) -> some View {
        HStack {
            Text("Daily Average")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(Color.minus.textSecondary)

            Spacer()

            Text(viewModel.dailyAverageSpent)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Color.minus.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func categoryBreakdownCard(_ viewModel: AnalyticsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Spending by Category")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(Color.minus.textSecondary)

            VStack(spacing: 16) {
                ForEach(Array(viewModel.analytics.categoryBreakdown.enumerated()), id: \.element.id) { index, category in
                    CategoryBreakdownRow(
                        name: category.name,
                        amount: viewModel.formattedAmount(category.amount),
                        percentageLabel: viewModel.percentageLabel(category.percentage),
                        fraction: category.percentage,
                        color: .categorical(at: index)
                    )
                }
            }
        }
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func savingsRecommendationCard(_ viewModel: AnalyticsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Savings Recommendation", systemImage: "info.circle")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.minus.textSecondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("Your split puts \(viewModel.savingsPreferences.needsPct)% towards needs, \(viewModel.savingsPreferences.wantsPct)% towards wants and \(viewModel.savingsPreferences.savingsPct)% into savings — a way to keep spending in check and put money aside consistently.")

                Text(viewModel.savingsPreferences.savingsGoalAmount == nil
                     ? String(localized: "Keep that up for \(viewModel.projectionPeriods) periods and you could build:")
                     : String(localized: "To reach your goal in \(viewModel.projectionPeriods) periods, put aside:"))

                Text(viewModel.projectionText)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.minus.textPrimary)
            }
            .font(.system(size: 14))
            .foregroundStyle(Color.minus.textSecondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("Current Savings")
                    .font(.subheadline)
                    .foregroundStyle(Color.minus.textSecondary)

                Text(viewModel.savingsPercentageLabel)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(viewModel.savingsGoalMet ? Color.spendingHeat(0) : Color.spendingHeat(1))

                SavingsProgressBar(
                    achievementRatio: viewModel.savingsAchievementRatio,
                    goalMet: viewModel.savingsGoalMet
                )

                HStack(alignment: .top) {
                    Text("Available: \(viewModel.formattedAmount(viewModel.actualSavings))")
                        .foregroundStyle(Color.minus.textSecondary)

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Ideal savings: \(viewModel.formattedAmount(viewModel.idealSavings))")
                            .strikethrough()
                            .foregroundStyle(Color.minus.textSecondary)
                        Text("Current savings: \(viewModel.formattedAmount(viewModel.actualSavings))")
                            .fontWeight(.semibold)
                            .foregroundStyle(viewModel.savingsGoalMet ? Color.spendingHeat(0) : Color.spendingHeat(1))
                    }
                }
                .font(.caption)
            }

            Divider()

            VStack(spacing: 10) {
                if viewModel.hasRecurringPayments {
                    savingsLegendRow(
                        title: "Recurring Expenses",
                        value: viewModel.recurringSpendLabel,
                        color: Color.minus.textSecondary
                    )
                }
                savingsLegendRow(
                    title: "One-Time Expenses",
                    value: viewModel.oneTimeSpendLabel,
                    color: viewModel.savingsGoalMet ? Color.spendingHeat(0) : Color.spendingHeat(1)
                )
            }

            if periodId == nil {
                Button {
                    router.shouldPresentNewBudgetSheet = true
                    router.popToRoot()
                } label: {
                    Text("New Savings Period")
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.minus.primaryAction)
                        .foregroundStyle(Color.minus.background)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func categoryLimitsCard(_ viewModel: AnalyticsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Category limits", systemImage: "gauge.with.needle")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.minus.textSecondary)

                Spacer()

                Button(viewModel.categoryLimits.isEmpty ? "Set one" : "Edit") {
                    isEditingLimits = true
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.minus.primaryAction)
            }

            if viewModel.categoryLimits.isEmpty {
                Text("Cap what a category may take out of a week or a whole period, and see how it's tracking.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.minus.textSecondary)
            } else {
                VStack(spacing: 14) {
                    ForEach(viewModel.categoryLimits) { status in
                        CategoryLimitRow(
                            status: status,
                            spentText: viewModel.formattedAmount(status.spent),
                            limitText: viewModel.formattedAmount(status.limit.amount),
                            remainingText: viewModel.formattedAmount(
                                status.remaining > 0 ? status.remaining : -status.remaining
                            )
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func savingsPocketsCard(_ viewModel: AnalyticsViewModel) -> some View {
        if !viewModel.pocketStatuses.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Label("Savings pockets", systemImage: "tray.full")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.minus.textSecondary)

                if let flow = viewModel.pocketFlow {
                    HStack(spacing: 16) {
                        savingsLegendRow(
                            title: "Added this period",
                            value: viewModel.formattedAmount(flow.added),
                            color: Color.minus.primaryAction
                        )
                        savingsLegendRow(
                            title: "Taken back",
                            value: viewModel.formattedAmount(flow.withdrawn),
                            color: Color.minus.textSecondary
                        )
                    }
                }

                VStack(spacing: 14) {
                    ForEach(viewModel.pocketStatuses) { status in
                        PocketRow(
                            status: status,
                            balanceText: viewModel.formattedAmount(status.balance),
                            targetText: status.pocket.target.map { viewModel.formattedAmount($0) },
                            onTap: { pocketBeingEdited = status.pocket }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(Color.minus.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func savingsLegendRow(title: LocalizedStringKey, value: String, color: Color) -> some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.minus.textPrimary)
            }

            Spacer()

            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
        }
    }

    private func emptyState(message: LocalizedStringKey) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 32))
                .foregroundStyle(Color.minus.textSecondary)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(Color.minus.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

private class PreviewPeriodRepository: PeriodRepository {
    func save(period: PeriodKey) async throws {}
    func getPeriod(id: UUID) async throws -> PeriodKey? { nil }
    func getPeriod(byExternalId externalId: String) async throws -> PeriodKey? { nil }
    func getActivePeriod() async throws -> PeriodKey? {
        PeriodKey(
            id: UUID(),
            startDate: Calendar.current.date(byAdding: .day, value: -10, to: Date())!,
            endDate: Calendar.current.date(byAdding: .day, value: 20, to: Date()),
            mappingNode: .activeBucket,
            totalBudget: 15000,
            currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY,
            periodType: .monthly,
            daysInPeriod: 30
        )
    }
    func getAllPeriods() async throws -> [PeriodKey] { [] }
    func closePeriod(id: UUID, finalEndDate: Date) async throws {}
    func deletePeriod(id: UUID) async throws {}
}

private class PreviewTransactionRepository: TransactionRepository {
    func save(transaction: Transaction) async throws {}
    func delete(transactionId: UUID) async throws {}
    func getTransaction(id: UUID) async throws -> Transaction? { nil }
    func getTransaction(byClientGeneratedId clientGeneratedId: String) async throws -> Transaction? { nil }
    func getAllTransactions() async throws -> [Transaction] { [] }
    func getTransactions(forCategory categoryId: UUID) async throws -> [Transaction] { [] }
    func getTransactions(between startDate: Date, and endDate: Date) async throws -> [Transaction] { [] }

    func getTransactions(forPeriod periodId: UUID) async throws -> [Transaction] {
        let categories: [(String, Double)] = [
            ("Groceries", 340), ("Transport", 210), ("Entertainment", 120),
            ("Coffee", 30), ("Rent", 500), ("Utilities", 90), ("Health", 45), ("Gifts", 25), ("Misc", 15)
        ]
        return categories.enumerated().map { index, entry in
            Transaction(
                id: UUID(),
                amount: Decimal(entry.1),
                createdAt: Calendar.current.date(byAdding: .day, value: -index, to: Date()) ?? Date(),
                clientGeneratedId: UUID().uuidString,
                periodId: periodId,
                categoryId: UUID(),
                categoryName: entry.0,
                isIncome: false
            )
        }
    }
}

#Preview {
    NavigationStack {
        AnalyticsView()
            .environment(NavigationRouter())
            .environment(\.dependencies, .preview(
                transactionRepository: PreviewTransactionRepository(),
                periodRepository: PreviewPeriodRepository()
            ))
    }
}

/// One pocket: what's in it, and how close that is to its target.
private struct PocketRow: View {
    let status: SavingsPocketStatus
    let balanceText: String
    let targetText: String?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(status.pocket.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.minus.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    (
                        Text(balanceText)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.minus.textPrimary)
                        + Text(targetText.map { " / \($0)" } ?? "")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.minus.textSecondary)
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }

                if let progress = status.progress {
                    ProgressView(value: progress)
                        .tint(Color.minus.primaryAction)
                }

                if let targetDate = status.pocket.targetDate {
                    Text("By \(Self.dateFormatter.string(from: targetDate))")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.minus.textSecondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()
}

/// Putting money into a pocket, or taking it back out.
private struct PocketEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    let pocket: SavingsPocket
    let viewModel: AnalyticsViewModel

    @State private var amountText = ""

    private var amount: Decimal? {
        let raw = CurrencyInputFormatter.stripFormatting(amountText)
        guard let value = Decimal(string: raw), value > 0 else { return nil }
        return value
    }

    var body: some View {
        VStack(spacing: 24) {
            Text(pocket.displayName)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color.minus.textPrimary)
                .padding(.top, 24)

            TextField("0.00", text: $amountText)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.minus.textPrimary)
                .onChange(of: amountText) { _, newValue in
                    let formatted = CurrencyInputFormatter.format(
                        CurrencyInputFormatter.stripFormatting(newValue)
                    )
                    if formatted != newValue { amountText = formatted }
                }

            Text("Putting money aside takes it out of what you can spend; taking it back returns it.")
                .font(.system(size: 13))
                .foregroundStyle(Color.minus.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            HStack(spacing: 10) {
                Button {
                    guard let amount else { return }
                    Task {
                        await viewModel.withdraw(amount, from: pocket)
                        dismiss()
                    }
                } label: {
                    Text("Take out")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .overlay {
                            Capsule().stroke(Color.minus.textSecondary.opacity(0.4), lineWidth: 1)
                        }
                        .foregroundStyle(Color.minus.textPrimary)
                }
                .buttonStyle(.plain)

                Button {
                    guard let amount else { return }
                    Task {
                        await viewModel.deposit(amount, into: pocket)
                        dismiss()
                    }
                } label: {
                    Text("Put aside")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.minus.primaryAction)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .disabled(amount == nil)
            .opacity(amount == nil ? 0.5 : 1)
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(Color.minus.background.ignoresSafeArea())
        .presentationSizing(.fitted)
    }
}

/// One category's limit and how it's tracking.
private struct CategoryLimitRow: View {
    let status: CategoryLimitStatus
    let spentText: String
    let limitText: String
    let remainingText: String

    private var paceColor: Color {
        switch status.pace {
        case .onTrack: return Color.minus.primaryAction
        case .ahead: return Color.minus.expensePill
        case .over: return Color.minus.destructive
        }
    }

    private var paceLabel: String {
        switch status.pace {
        case .onTrack: return String(localized: "On track")
        case .ahead: return String(localized: "Going fast")
        case .over: return String(localized: "Over")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(status.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.minus.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(paceLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(paceColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(paceColor.opacity(0.18))
                    .clipShape(Capsule())
            }

            ProgressView(value: status.projectedFraction())
                .tint(paceColor)

            HStack {
                Text("\(spentText) of \(limitText)")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.minus.textSecondary)

                Spacer()

                Text(status.remaining >= 0
                     ? String(localized: "\(remainingText) left")
                     : String(localized: "\(remainingText) over"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(status.remaining >= 0 ? Color.minus.textSecondary : paceColor)
            }

            Text(status.limit.unit == .WEEKLY
                 ? String(localized: "This week")
                 : String(localized: "This budget period"))
                .font(.system(size: 12))
                .foregroundStyle(Color.minus.textSecondary)
        }
    }
}

/// Setting, changing and clearing limits, one category at a time.
private struct CategoryLimitsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: AnalyticsViewModel

    @State private var selectedCategory: String?
    @State private var amountText = ""
    @State private var unit: CategoryLimitUnit = .PERIOD

    private var amount: Decimal? {
        let raw = CurrencyInputFormatter.stripFormatting(amountText)
        guard let value = Decimal(string: raw), value > 0 else { return nil }
        return value
    }

    private var existingLimits: [String: CategoryLimit] {
        Dictionary(
            uniqueKeysWithValues: viewModel.categoryLimits.map { ($0.name, $0.limit) }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Category") {
                    Picker("Category", selection: $selectedCategory) {
                        Text("Pick one").tag(String?.none)
                        ForEach(viewModel.limitableCategories) { category in
                            Text(category.name).tag(String?.some(category.name))
                        }
                    }
                }

                if let selectedCategory {
                    Section("Limit") {
                        HStack {
                            Text("Amount")
                            Spacer()
                            TextField("0.00", text: $amountText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 140)
                        }

                        Picker("Resets", selection: $unit) {
                            Text("Every week").tag(CategoryLimitUnit.WEEKLY)
                            Text("Every budget period").tag(CategoryLimitUnit.PERIOD)
                        }

                        Button("Save limit") {
                            guard let amount else { return }
                            Task {
                                await viewModel.setLimit(
                                    CategoryLimit(amount: amount, unit: unit),
                                    forCategoryNamed: selectedCategory
                                )
                                dismiss()
                            }
                        }
                        .disabled(amount == nil)

                        if existingLimits[selectedCategory] != nil {
                            Button("Remove limit", role: .destructive) {
                                Task {
                                    await viewModel.setLimit(nil, forCategoryNamed: selectedCategory)
                                    dismiss()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Category limits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            // Picking a category shows what it already has, so editing starts
            // from the current limit instead of a blank field.
            .onChange(of: selectedCategory) { _, newValue in
                guard let newValue, let existing = existingLimits[newValue] else {
                    amountText = ""
                    unit = .PERIOD
                    return
                }
                amountText = "\(existing.amount)"
                unit = existing.unit
            }
        }
    }
}
