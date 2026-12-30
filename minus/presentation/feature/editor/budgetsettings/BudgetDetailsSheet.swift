//
//  BudgetDetailsSheet.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 10/05/26.
//

import SwiftUI

struct BudgetDetailsSheet: View {
    @Environment(\.dismiss) var dismiss
    let viewModel: BudgetPeriodViewModel

    @State private var showEndPeriodAlert = false
    @State private var showEditBudgetSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 12) {
                        PeriodSpendingCard(
                            spentAmount: viewModel.periodSpentAmount,
                            totalAmount: viewModel.periodTotalBudgetAmount,
                            availablePercentage: viewModel.periodAvailablePercentage,
                            availableColor: viewModel.periodPillColor
                        )

                        moneyFlowCards
                    }

                    // An open budget has no window to pick: it shows its whole
                    // balance, so the picker would be a choice with no effect.
                    if viewModel.activePeriod?.periodType != .open {
                    VStack(alignment: .leading, spacing: 12) {
                        // A period too short for a window gets no segment for
                        // it, and with a single window left there is nothing to
                        // choose — the question and the picker both go, leaving
                        // just the amount below.
                        if viewModel.availableSplitModes.count > 1 {
                            Text(String(localized: "How do you want to split your budget?"))
                                .font(.subheadline)
                                .foregroundStyle(Color.minus.textSecondary)
                                .padding(.horizontal, 4)

                            Picker(String(localized: "Split budget"), selection: Binding(
                                get: { viewModel.selectedSplitMode },
                                set: { viewModel.updateSplitMode($0) }
                            )) {
                                ForEach(viewModel.availableSplitModes, id: \.self) { period in
                                    Text(period.displayTitle).tag(period)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        PeriodCard(
                            title: viewModel.selectedSplitMode.displayTitle,
                            amount: splitAmount(for: viewModel.selectedSplitMode),
                            isSelected: true
                        ) {}
                        .allowsHitTesting(false)
                    }
                    }

                    if !viewModel.reservedChargeRows.isEmpty {
                        reservedChargesSection
                    }

                    if let bannerText = carryOverBannerText {
                        CarryOverInfoBanner(text: bannerText)
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { endPeriodButton }
            .background(Color.minus.background.ignoresSafeArea())
            .navigationTitle(String(localized: "Period Details"))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await viewModel.loadSpending()
                await viewModel.refreshCarryOverPreview()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.minus.textSecondary)
                    }
                    .accessibilityLabel(String(localized: "Close"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.populateFormFromActivePeriod()
                        showEditBudgetSheet = true
                    } label: {
                        Image(systemName: "pencil")
                            .foregroundStyle(Color.minus.textSecondary)
                    }
                    .accessibilityLabel(String(localized: "Edit budget"))
                }
            }
            .sheet(isPresented: $showEditBudgetSheet) {
                NewBudgetPeriodSheet(viewModel: viewModel, isEditing: true)
            }
            .alert(String(localized: "Error"), isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button(String(localized: "OK")) { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            
            // generate "alert dialog" for ending early the period
            .presentationSizing(.fitted)
            .confirmationDialog(String(localized: "End current period?"), isPresented: $showEndPeriodAlert, titleVisibility: .visible) {
                Button(String(localized: "End and start a new one"), role: .destructive) {
                    Task {
                        await viewModel.finishPeriodEarly()
                    }
                    dismiss()
                }

                Button(String(localized: "Cancel"), role: .cancel) { }
            } message: {
                Text(String(localized: "This will close out this period's history and ask you for the new period's details."))
            }
        }
    }

    private var moneyFlowCards: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            MinMaxSpentCard(
                title: "Income",
                value: viewModel.periodIncomeAmount,
                trendValues: viewModel.periodIncome.trend,
                highlightIndex: viewModel.periodIncome.peakIndex,
                tint: .categorical(at: 0),
                textGradientEdge: .bottom
            )
            MinMaxSpentCard(
                title: "Expenses",
                value: viewModel.periodExpensesAmount,
                trendValues: viewModel.periodExpenses.trend,
                highlightIndex: viewModel.periodExpenses.peakIndex,
                tint: .categorical(at: 1),
                textGradientEdge: .bottom
            )
        }
    }

    /// Pinned under the scrolling content, so it is always at the very bottom.
    private var endPeriodButton: some View {
        Button(role: .destructive) {
            showEndPeriodAlert = true
        } label: {
            Text(String(localized: "End savings period early"))
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.minus.destructive.opacity(0.15))
                .foregroundStyle(Color.minus.destructive)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.minus.background)
    }

    private var reservedChargesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Set aside for upcoming charges"))
                .font(.subheadline)
                .foregroundStyle(Color.minus.textSecondary)
                .padding(.horizontal, 4)

            VStack(spacing: 10) {
                ForEach(viewModel.reservedChargeRows) { row in
                    HStack {
                        Text(row.name)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.minus.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 12)

                        Text(row.amount)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.minus.textPrimary)
                    }
                }

                Divider()

                HStack {
                    Text(String(localized: "Total reserved"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.minus.textSecondary)

                    Spacer(minLength: 12)

                    Text(viewModel.reservedChargesTotalAmount)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.minus.textPrimary)
                }
            }
            .padding(16)
            .background(Color.minus.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(String(localized: "Held back from day one, so the amount above only shows what's truly free to spend."))
                .font(.footnote)
                .foregroundStyle(Color.minus.textSecondary)
                .padding(.horizontal, 4)
        }
    }

    private var carryOverBannerText: String? {
        // Mid-period everything is still "unspent", so this only means
        // something once the period is about to end.
        guard let active = viewModel.activePeriod, active.isEnding(),
              let preview = viewModel.carryOverPreview else { return nil }

        let symbol = Currency.find(byCode: active.currency)?.symbol ?? "$"
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        let amountText = "\(symbol)\(formatter.string(from: preview.amount as NSDecimalNumber) ?? "0")"

        switch preview.strategy {
        case .SPLIT_EQUALLY:
            return String(localized: "You have \(amountText) left unspent. When this period ends, it will be spread across every day of your next budget.")
        case .ADD_TO_FIRST_DAY:
            return String(localized: "You have \(amountText) left unspent. When this period ends, it will be added to the first day of your next budget.")
        case .ASK_ALWAYS:
            return String(localized: "You have \(amountText) left unspent. You'll be asked whether to add or discard it when you create your next budget.")
        }
    }

    private func splitAmount(for period: BudgetPeriod) -> String {
        guard let active = viewModel.activePeriod else { return "$0" }
        let symbol = Currency.find(byCode: active.currency)?.symbol ?? "$"
        let amount = viewModel.splitAmount(for: period)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 0
        return "\(symbol)\(formatter.string(from: amount as NSDecimalNumber) ?? "0")"
    }
}

extension BudgetPeriod {
    var displayTitle: String {
        switch self {
        case .daily: return String(localized: "Daily")
        case .weekly: return String(localized: "Weekly")
        case .biweekly: return String(localized: "Biweekly")
        case .monthly: return String(localized: "Monthly")
        case .open: return String(localized: "Open")
        }
    }
}
private class PreviewRecurrentOccurrenceRepository: RecurrentOccurrenceRepository {
    func getRecurrentOccurrences() async throws -> [RecurrentOccurrence] { [] }
    func save(recurrentOccurrences: [RecurrentOccurrence]) async throws {}
}

private class PreviewPeriodRepository: PeriodRepository {
    func save(period: PeriodKey) async throws {}
    func getPeriod(id: UUID) async throws -> PeriodKey? { nil }
    func getPeriod(byExternalId externalId: String) async throws -> PeriodKey? { nil }
    func getActivePeriod() async throws -> PeriodKey? {
        PeriodKey(
            id: UUID(),
            startDate: Date(),
            endDate: Calendar.current.date(byAdding: .month, value: 1, to: Date()),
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
    func getTransactions(forPeriod periodId: UUID) async throws -> [Transaction] { [] }
    func getTransactions(forCategory categoryId: UUID) async throws -> [Transaction] { [] }
    func getTransactions(between startDate: Date, and endDate: Date) async throws -> [Transaction] { [] }
}

#Preview {
    BudgetDetailsSheet(
        viewModel: {
            let vm = BudgetPeriodViewModel(
                periodRepo: PreviewPeriodRepository(),
                transactionRepo: PreviewTransactionRepository(),
                occurrenceRepo: PreviewRecurrentOccurrenceRepository(),
                splitModePreferenceRepo: UserDefaultsSplitModePreferenceRepository(),
                reservedChargesPreferenceRepo: UserDefaultsReservedChargesPreferenceRepository()
            )
            vm.activePeriod = PeriodKey(
                id: UUID(),
                startDate: Date(),
                endDate: Calendar.current.date(byAdding: .month, value: 1, to: Date()),
                mappingNode: .activeBucket,
                totalBudget: 15000,
                currency: "MXN",
                remainingStrategy: .SPLIT_EQUALLY,
                periodType: .monthly,
                daysInPeriod: 30
            )
            return vm
        }()
    )
}

