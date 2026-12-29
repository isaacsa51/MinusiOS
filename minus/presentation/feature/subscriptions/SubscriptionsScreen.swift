//
//  SubscriptionsScreen.swift
//  minus
//

import SwiftUI

/// Everything planned: what it costs a month, when it falls, and what to do
/// about the charges coming up.
struct SubscriptionsScreen: View {
    @Environment(NavigationRouter.self) private var router
    @Environment(\.dependencies) private var dependencies
    @State private var viewModel: SubscriptionsViewModel?
    @State private var viewMode: PlannedViewMode = .period
    @State private var selectedDay: SelectedDay?
    @State private var chargeToDelete: Transaction?
    @State private var resolvedCount = 0

    private struct SelectedDay: Identifiable {
        var id: Date { date }
        let date: Date
    }

    var body: some View {
        Group {
            if let viewModel, !viewModel.isLoading {
                if viewModel.overview.isEmpty {
                    emptyState
                } else {
                    content(viewModel)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.minus.background.ignoresSafeArea())
        .navigationTitle("Planned Expenses")
        .navigationBarTitleDisplayMode(.large)
        .minusTapFeedback(trigger: resolvedCount)
        .task {
            guard viewModel == nil else { return }
            let vm = SubscriptionsViewModel(
                transactionRepo: dependencies.transactionRepository,
                periodRepo: dependencies.periodRepository,
                categoryRepo: dependencies.categoryRepository,
                occurrenceRepo: dependencies.recurrentOccurrenceRepository
            )
            viewModel = vm
            await vm.load()
        }
        .sheet(item: $selectedDay) { day in
            if let viewModel {
                PlannedDaySheet(viewModel: viewModel, day: day.date)
            }
        }
        .alert("Delete planned expense?", isPresented: Binding(
            get: { chargeToDelete != nil },
            set: { if !$0 { chargeToDelete = nil } }
        ), presenting: chargeToDelete) { transaction in
            Button("Delete", role: .destructive) {
                Task { await viewModel?.delete(transaction) }
            }
            Button("Cancel", role: .cancel) { }
        } message: { transaction in
            Text("\(viewModel?.name(of: transaction) ?? "") will be removed from your history and won't be charged again.")
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel?.errorMessage != nil },
            set: { if !$0 { viewModel?.errorMessage = nil } }
        )) {
            Button("OK") { viewModel?.errorMessage = nil }
        } message: {
            Text(viewModel?.errorMessage ?? "")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Nothing planned yet",
            systemImage: "repeat",
            description: Text("Mark an expense as recurring from the numpad and it will show up here.")
        )
    }

    private func content(_ viewModel: SubscriptionsViewModel) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                heroCard(viewModel)

                Picker("View", selection: $viewMode.animation(.easeInOut(duration: 0.2))) {
                    ForEach(PlannedViewMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                overviewSection(viewModel)

                frequencyBreakdown(viewModel)

                if !viewModel.overview.dueSoon.isEmpty {
                    HintTip(
                        icon: "checkmark.circle",
                        text: "Marking a charge paid records the expense for you. Skip it if the money isn't going out this time.",
                        storageKey: HintTipKey.subscriptionsDue
                    )
                }

                chargeSection("Due soon", viewModel.overview.dueSoon, viewModel)
                chargeSection("Upcoming", viewModel.overview.upcoming, viewModel)
            }
            .padding(16)
        }
    }

    // MARK: - Hero

    private func heroCard(_ viewModel: SubscriptionsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Monthly commitment")
                .font(.subheadline)
                .foregroundStyle(Color.minus.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(viewModel.amountText(viewModel.overview.monthlyTotal))
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Color.minus.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("/mo")
                    .font(.headline)
                    .foregroundStyle(Color.minus.textSecondary)
            }

            if let share = viewModel.committedShare {
                Text("\(share.formatted(.percent.precision(.fractionLength(0)))) of your budget this period")
                    .font(.subheadline)
                    .foregroundStyle(Color.minus.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.minus.primaryAction.opacity(0.22))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Calendar, week and categories

    @ViewBuilder
    private func overviewSection(_ viewModel: SubscriptionsViewModel) -> some View {
        switch viewMode {
        case .period:
            PlannedPeriodCalendar(viewModel: viewModel) { selectedDay = SelectedDay(date: $0) }
        case .week:
            PlannedWeekCard(viewModel: viewModel) { selectedDay = SelectedDay(date: $0) }
        case .category:
            let shares = viewModel.categoryShares(of: viewModel.periodCharges)
            Group {
                if shares.isEmpty {
                    Text("Nothing planned in this period")
                        .font(.subheadline)
                        .foregroundStyle(Color.minus.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    CategoryBarChart(shares: shares)
                }
            }
            .padding(20)
            .background(Color.minus.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - Lists

    @ViewBuilder
    private func chargeSection(
        _ title: LocalizedStringKey,
        _ charges: [UpcomingCharge],
        _ viewModel: SubscriptionsViewModel
    ) -> some View {
        if !charges.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle(title)

                ForEach(charges) { charge in
                    PlannedChargeCard(
                        name: viewModel.name(of: charge.transaction),
                        detail: SubscriptionsViewModel.dueText(for: charge.nextChargeDate),
                        amount: viewModel.amountText(charge.transaction.amount),
                        color: viewModel.color(for: charge.transaction),
                        onMarkPaid: {
                            resolvedCount += 1
                            Task { await viewModel.markPaid(charge.transaction, occurrenceDate: charge.nextChargeDate) }
                        },
                        onSkip: {
                            resolvedCount += 1
                            Task { await viewModel.skip(charge.transaction, occurrenceDate: charge.nextChargeDate) }
                        },
                        onEdit: { edit(charge.transaction) },
                        onDelete: { chargeToDelete = charge.transaction }
                    )
                }
            }
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Color.minus.textPrimary)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }

    /// Editing happens on the numpad, the same as from the history.
    private func edit(_ transaction: Transaction) {
        router.pendingEditTransaction = PendingEditTransaction(
            id: transaction.id,
            amount: NSDecimalNumber(decimal: transaction.amount).doubleValue,
            categoryName: transaction.categoryName,
            date: transaction.createdAt,
            isIncome: transaction.isIncome,
            extraNote: transaction.extraNote
        )
        router.popToRoot()
    }

    /// Only worth showing when there is more than one cycle to compare.
    @ViewBuilder
    private func frequencyBreakdown(_ viewModel: SubscriptionsViewModel) -> some View {
        let rows = viewModel.frequencyTotals

        if rows.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Per month, by cycle")

                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        LabeledContent {
                            Text(viewModel.amountText(row.amount))
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.minus.textPrimary)
                        } label: {
                            Text(row.frequency.displayName)
                                .foregroundStyle(Color.minus.textPrimary)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if row.id != rows.last?.id {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(Color.minus.surface)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }
}
