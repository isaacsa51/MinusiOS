//
//  EditorView.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import Foundation
import SwiftUI

struct EditorView: View {
    @Environment(NavigationRouter.self) var router
    @Environment(\.dependencies) private var dependencies
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var viewModel: EditorViewModel?
    @State private var budgetVM: BudgetPeriodViewModel?
    @State private var isShowingBudgetDetailsSheet = false
    @State private var isShowingBudgetFormulaSheet = false
    @State private var isChoosingSurplus = false
    /// Alternates the pill between its normal state and the unused-budget
    /// prompt while an ASK_ME day is still undecided.
    @State private var isFlashingUnusedBudget = false
    @State private var isShowingHistorySheet = false
    @State private var amountDragOffset: CGFloat = 0
    @AppStorage("useCreditCardPayments") private var useCreditCardPayments = false
    @AppStorage("creditCardCutoffDay") private var creditCardCutoffDay = 0
    @AppStorage("useTransactionNotes") private var useTransactionNotes = false
    @State private var showCreditCardCutoffPrompt = false
    @State private var creditCardCutoffDayInput = ""
    /// Bumped by every tap in the pill row so `minusTapFeedback` fires again
    /// on repeated taps of the same control.
    @State private var pillRowTaps = 0

    private var showUnusedBudgetPrompt: Bool {
        budgetVM?.hasPendingSurplusDecision == true && isFlashingUnusedBudget && !isChoosingSurplus
    }

    private func decideSurplus(_ decision: DailySurplusDecision) {
        withAnimation(.easeInOut(duration: 0.25)) { isChoosingSurplus = false }
        isFlashingUnusedBudget = false
        Task { await budgetVM?.decidePendingSurplus(decision) }
    }

    /// An iPhone on its side, where the numpad goes beside the amount.
    private var isShort: Bool { verticalSizeClass == .compact }

    private static let screenSpace = "editor"
    private let openSheetThreshold: CGFloat = 60
    private let dragResistance: CGFloat = 0.4

    var body: some View {
        GeometryReader { geo in
            if let viewModel {
                let layout = isShort
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                    : AnyLayout(VStackLayout(spacing: 0))

                layout {
                    VStack(spacing: 0) {
                        // An iPhone on its side has no room for this row above
                        // the keyboard.
                        if !isShort || geo.size.height > 220 {
                            HStack(spacing: 12) {
                                if viewModel.isEditing {
                                    Button {
                                        pillRowTaps += 1
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            viewModel.clearAll()
                                        }
                                    } label: {
                                        BudgetPillView(
                                            title: "",
                                            amount: "",
                                            pillColor: Color.minus.destructive,
                                            progress: 1.0
                                        )
                                        .overlay {
                                            Text("Tap here to cancel edit")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(Color.minus.destructive)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .transition(.blurReplace)
                                } else if viewModel.isIncomeOrDecreaseMode {
                                    let pillColor = viewModel.transactionMode == .income
                                        ? Color.minus.success
                                        : Color.minus.primaryAction
                                    let effect = viewModel.transactionMode == .income
                                        ? String(localized: "\(viewModel.amount) will be added")
                                        : String(localized: "\(viewModel.amount) will be subtracted")
                                    Button {
                                        pillRowTaps += 1
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            viewModel.clearAll()
                                        }
                                    } label: {
                                        BudgetPillView(
                                            title: "",
                                            amount: "",
                                            pillColor: pillColor,
                                            progress: 0.0
                                        )
                                        .overlay {
                                            Text(effect)
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(pillColor)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.7)
                                                .padding(.horizontal, 12)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .transition(.blurReplace)
                                } else {
                                    BudgetPillView(
                                        title: showUnusedBudgetPrompt
                                            ? String(localized: "Remaining budget")
                                            : (budgetVM?.pillTitle ?? "Loading..."),
                                        subtitle: showUnusedBudgetPrompt
                                            ? String(localized: "Unused budget: \(budgetVM?.pendingSurplusAmount ?? "")")
                                            : nil,
                                        amount: budgetVM?.pillAmount ?? "...",
                                        pillColor: budgetVM?.pillColor ?? Color.minus.textSecondary,
                                        progress: budgetVM?.spendingProgress ?? 0,
                                        isExceeded: showUnusedBudgetPrompt ? false : (budgetVM?.isExceeded ?? false)
                                    )
                                    .animation(.easeInOut(duration: 0.35), value: showUnusedBudgetPrompt)
                                    .contentShape(Capsule())
                                    // Peer gestures rather than a Button plus a
                                    // simultaneous long press: a Button still fires its
                                    // action when the finger lifts after a long hold,
                                    // which would open both sheets at once.
                                    .onTapGesture {
                                        pillRowTaps += 1
                                        if budgetVM?.hasPendingSurplusDecision == true {
                                            withAnimation(.easeInOut(duration: 0.25)) { isChoosingSurplus = true }
                                        } else {
                                            isShowingBudgetDetailsSheet = true
                                        }
                                    }
                                    .onLongPressGesture(minimumDuration: 0.45) {
                                        isShowingBudgetFormulaSheet = true
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityHint(Text("Opens the period sheet"))
                                    .accessibilityAction(named: Text("How it's calculated")) {
                                        isShowingBudgetFormulaSheet = true
                                    }
                                    .transition(.blurReplace)
                                }

                                if !viewModel.isEditing && !viewModel.isIncomeOrDecreaseMode {
                                    Spacer()

                                    if viewModel.hasValue {
                                        HStack(spacing: 4) {
                                            if useCreditCardPayments {
                                                Button {
                                                    pillRowTaps += 1
                                                    withAnimation(.easeInOut(duration: 0.2)) {
                                                        viewModel.isCreditCardCharge.toggle()
                                                    }
                                                    if viewModel.isCreditCardCharge && creditCardCutoffDay == 0 {
                                                        creditCardCutoffDayInput = ""
                                                        showCreditCardCutoffPrompt = true
                                                    }
                                                } label: {
                                                    Image(systemName: viewModel.isCreditCardCharge ? "creditcard.fill" : "creditcard")
                                                        .font(.system(size: 24, weight: .semibold))
                                                        .foregroundStyle(
                                                            viewModel.isCreditCardCharge
                                                                ? Color.minus.primaryAction
                                                                : Color.minus.textSecondary
                                                        )
                                                        .frame(width: 44, height: 44)
                                                }
                                                .accessibilityLabel("Credit card charge")
                                                .transition(.blurReplace)
                                            }

                                            Button {
                                                pillRowTaps += 1
                                                withAnimation(.easeInOut(duration: 0.2)) {
                                                    viewModel.isRecurring.toggle()
                                                    if viewModel.isRecurring {
                                                        viewModel.showRecurrenceOptions = true
                                                    }
                                                }
                                            } label: {
                                                Image(systemName: viewModel.isRecurring ? "repeat.circle.fill" : "repeat.circle")
                                                    .font(.system(size: 24, weight: .semibold))
                                                    .foregroundStyle(
                                                        viewModel.isRecurring
                                                            ? Color.minus.primaryAction
                                                            : Color.minus.textSecondary
                                                    )
                                                    .frame(width: 44, height: 44)
                                            }
                                            .accessibilityLabel("Recurring payment")
                                            .transition(.blurReplace)
                                        }
                                    } else {
                                        HStack(spacing: 12) {
                                            Button(action: {
                                                pillRowTaps += 1
                                                router.navigate(to: .analytics(periodId: nil))
                                            }) {
                                                Image(systemName: "chart.line.uptrend.xyaxis")
                                                    .font(.system(size: 20, weight: .semibold))
                                                    .foregroundStyle(Color.minus.textPrimary)
                                                    .frame(width: 44, height: 44)
                                            }
                                            .accessibilityLabel("Analytics")

                                            Button(action: {
                                                pillRowTaps += 1
                                                router.navigate(to: .settings)
                                            }) {
                                                Image(systemName: "gearshape")
                                                    .font(.system(size: 20, weight: .semibold))
                                                    .foregroundStyle(Color.minus.textPrimary)
                                                    .frame(width: 44, height: 44)
                                            }
                                            .accessibilityLabel("Settings")
                                        }
                                        .transition(.blurReplace)
                                    }
                                }
                            }
                            .animation(.easeInOut(duration: 0.25), value: viewModel.hasValue)
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                        }

                        if viewModel.isEditing {
                            EditingDateHeader(date: Binding(
                                get: { viewModel.editingDate ?? Date() },
                                set: { viewModel.editingDate = $0 }
                            ))
                            .transition(.blurReplace)
                        }

                        AmountDisplay(viewModel: viewModel)
                            .padding(.top, viewModel.isEditing ? 8 : 16)
                            .offset(y: amountDragOffset)
                            .contentShape(Rectangle())
                            .gesture(amountDragGesture)

                        if viewModel.isRecurring {
                            HStack(spacing: 4) {
                                Image(systemName: "repeat")
                                    .font(.system(size: 12))
                                Text(viewModel.selectedFrequency.displayName)
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(Color.minus.primaryAction)
                            .transition(.opacity)
                        }

                        Spacer()

                        if viewModel.hasValue {
                            HintTip(
                                icon: "arrow.triangle.branch",
                                text: "Name two categories with a plus — comida+taxi — to split the amount between them.",
                                storageKey: HintTipKey.editorCategories
                            )
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                        }

                        CategoryInputRow(
                            viewModel: viewModel,
                            showsNote: useTransactionNotes,
                            screenSpace: .named(Self.screenSpace)
                        )
                        // Its category list opens over everything above it.
                        .zIndex(1)

                        if viewModel.hasValue, !viewModel.splitPreview.isEmpty {
                            SplitPreviewStrip(
                                parts: viewModel.splitPreview,
                                currencySymbol: Currency.find(
                                    byCode: budgetVM?.activePeriod?.currency ?? ""
                                )?.symbol ?? "$"
                            )
                            .transition(.opacity)
                        }

                        if viewModel.hasValue, let limit = viewModel.activeCategoryLimit {
                            CategoryLimitStrip(
                                status: limit,
                                pending: viewModel.pendingAmountForLimit,
                                currencySymbol: Currency.find(
                                    byCode: budgetVM?.activePeriod?.currency ?? ""
                                )?.symbol ?? "$"
                            )
                            .transition(.opacity)
                        }
                    }
                    // Its category list opens over the numpad's side too.
                    .zIndex(1)

                    Group {
                        if isChoosingSurplus, let budgetVM {
                            SurplusDecisionPad(
                                amount: budgetVM.pendingSurplusAmount,
                                onSpread: { decideSurplus(.spreadOverRemaining) },
                                onCarry: { decideSurplus(.carryToToday) },
                                onCancel: { withAnimation(.easeInOut(duration: 0.25)) { isChoosingSurplus = false } }
                            )
                            .transition(.blurReplace)
                        } else {
                            EditorNumpad(viewModel: viewModel)
                                .frame(maxHeight: isShort
                                    ? NumpadMetrics.sideHeight(in: geo.size)
                                    : NumpadMetrics.height(in: geo.size))
                                .frame(minHeight: isShort ? NumpadMetrics.sideHeight(in: geo.size) : nil)
                                .padding(isShort ? .top : .bottom, isShort ? NumpadMetrics.spacing : 20)
                                .transition(.blurReplace)
                        }
                    }
                    // First to get its height; what's above keeps the rest.
                    .layoutPriority(isShort ? 0 : 1)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: isShort ? .top : .center)
                .coordinateSpace(.named(Self.screenSpace))
            }
        }
        // Upright, the numpad is as tall as the keyboard that replaces it. Side
        // by side, the inputs have to move up out of its way.
        .ignoresSafeArea(.keyboard, edges: isShort ? [] : .bottom)
        .background(Color.minus.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if viewModel == nil {
                viewModel = EditorViewModel(
                    transactionRepo: dependencies.transactionRepository,
                    periodRepo: dependencies.periodRepository,
                    categoryRepo: dependencies.categoryRepository
                )
            }
            if budgetVM == nil {
                budgetVM = BudgetPeriodViewModel(
                    periodRepo: dependencies.periodRepository,
                    transactionRepo: dependencies.transactionRepository,
                    occurrenceRepo: dependencies.recurrentOccurrenceRepository,
                    splitModePreferenceRepo: dependencies.splitModePreferenceRepository,
                    reservedChargesPreferenceRepo: dependencies.reservedChargesPreferenceRepository
                )
            }
            let localBudgetVM = budgetVM
            viewModel?.onTransactionSaved = {
                await localBudgetVM?.loadSpending()
            }
            await budgetVM?.checkActivePeriod()
            await viewModel?.loadSavedCategories()
            await RefreshRecurringNotificationsUseCase(transactionRepository: dependencies.transactionRepository).execute()
        }
        .sheet(isPresented: $isShowingBudgetDetailsSheet) {
            if let vm = budgetVM {
                BudgetDetailsSheet(viewModel: vm)
            }
        }
        .sheet(isPresented: $isShowingBudgetFormulaSheet) {
            if let vm = budgetVM {
                BudgetFormulaSheet(viewModel: vm)
            }
        }
        .sensoryFeedback(trigger: isShowingBudgetFormulaSheet) { _, isPresented in
            isPresented ? .impact(weight: .medium) : nil
        }
        .minusTapFeedback(trigger: pillRowTaps)
        .task(id: budgetVM?.hasPendingSurplusDecision) {
            guard budgetVM?.hasPendingSurplusDecision == true else {
                isFlashingUnusedBudget = false
                return
            }
            // Cancelled automatically when the pending state clears or the view
            // goes away, so the alternation stops with it.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                isFlashingUnusedBudget.toggle()
            }
        }
        .sheet(isPresented: Binding(
            get: { budgetVM?.showNewBudgetSheet ?? false },
            set: { budgetVM?.showNewBudgetSheet = $0 }
        )) {
            if let vm = budgetVM {
                NewBudgetPeriodSheet(viewModel: vm)
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel?.showRecurrenceOptions ?? false },
            set: { viewModel?.showRecurrenceOptions = $0 }
        )) {
            if let vm = viewModel {
                RecurrenceOptionsSheet(viewModel: vm)
            }
        }
        .topSheet(isPresented: $isShowingHistorySheet) {
            HistoryView(activePeriod: budgetVM?.activePeriod) { tx in
                viewModel?.startEditing(
                    id: tx.id,
                    amount: NSDecimalNumber(decimal: tx.amount).doubleValue,
                    categoryName: tx.categoryName,
                    date: tx.createdAt,
                    isIncome: tx.isIncome,
                    extraNote: tx.extraNote
                )
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    isShowingHistorySheet = false
                }
            }
        }
        // The strip follows whatever is typed, so the lookup runs on every
        // change rather than only when the editor appears.
        .onChange(of: viewModel?.categoryText ?? "") { _, _ in
            Task { await viewModel?.refreshCategoryLimit() }
        }
        .onChange(of: isShowingHistorySheet) { _, isShowing in
            if !isShowing {
                Task { await budgetVM?.loadSpending() }
            }
        }
        .onChange(of: router.pendingEditTransaction) { _, pending in
            guard let pending else { return }
            viewModel?.startEditing(
                id: pending.id, amount: pending.amount, categoryName: pending.categoryName,
                date: pending.date, isIncome: pending.isIncome, extraNote: pending.extraNote
            )
            router.pendingEditTransaction = nil
        }
        .onChange(of: router.shouldPresentNewBudgetSheet) { _, shouldPresent in
            guard shouldPresent else { return }
            budgetVM?.resetForm()
            budgetVM?.showNewBudgetSheet = true
            router.shouldPresentNewBudgetSheet = false
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel?.errorMessage != nil },
            set: { if !$0 { viewModel?.errorMessage = nil } }
        )) {
            Button("OK") { viewModel?.errorMessage = nil }
        } message: {
            Text(viewModel?.errorMessage ?? "")
        }
        .alert("Your card's cutoff day", isPresented: $showCreditCardCutoffPrompt) {
            TextField("Day of month (1-31)", text: $creditCardCutoffDayInput)
                .keyboardType(.numberPad)
            Button("Save") {
                if let day = Int(creditCardCutoffDayInput), (1...31).contains(day) {
                    creditCardCutoffDay = day
                }
            }
            Button("Cancel", role: .cancel) {
                viewModel?.isCreditCardCharge = false
            }
        } message: {
            Text("Enter the day of the month your credit card cuts off, to track this expense.")
        }
    }

    private var amountDragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard value.translation.height > 0 else { return }
                amountDragOffset = value.translation.height * dragResistance
            }
            .onEnded { value in
                if value.translation.height > openSheetThreshold {
                    openHistorySheet()
                } else {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                        amountDragOffset = 0
                    }
                }
            }
    }

    private func openHistorySheet() {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            amountDragOffset = 0
            isShowingHistorySheet = true
        }
    }
}

private struct AmountDisplay: View {
    let viewModel: EditorViewModel

    private var amountColor: Color {
        switch viewModel.transactionMode {
        case .expense: return Color.minus.textPrimary
        case .income: return Color.minus.success
        case .decrease: return Color.minus.primaryAction
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(viewModel.amount)
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(amountColor)
                .padding(.trailing, 20)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .trailing)

            if let result = viewModel.expressionResult {
                Text(result)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.minus.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 20)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: viewModel.expressionResult != nil)
    }
}

private struct EditingDateHeader: View {
    @Binding var date: Date

    var body: some View {
        HStack(spacing: 12) {
            DatePicker("Date", selection: $date, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Color.minus.primaryAction)

            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Color.minus.primaryAction)

            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }
}

private struct EditorNumpad: View {
    let viewModel: EditorViewModel

    var body: some View {
        NumpadView(
            onButtonTapped: { button in
                if button.icon == "checkmark" {
                    viewModel.saveTransaction()
                } else {
                    viewModel.processNumber(button: button)
                }
            },
            onDeleteLongPressed: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.clearAll()
                }
            }
        )
    }
}

#Preview {
    NavigationStack {
        EditorView()
            .environment(NavigationRouter())
    }
}
