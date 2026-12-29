import SwiftUI

/// Two steps: the period itself, then how it behaves.
struct NewBudgetPeriodSheet: View {
    @Environment(\.dismiss) var dismiss
    @Bindable var viewModel: BudgetPeriodViewModel
    /// Changes the active period in place instead of starting the next one.
    var isEditing = false

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(Color.minus.textSecondary.opacity(0.4))
                .frame(width: 36, height: 5)
                .padding(.top, 10)

            if viewModel.formStep == 0 {
                periodStep
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            } else {
                BudgetBehaviorStep(
                    viewModel: viewModel,
                    onBack: { withAnimation(.easeInOut(duration: 0.25)) { viewModel.formStep = 0 } },
                    onApply: { Task { await apply() } }
                )
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                ))
            }
        }
        .background(Color.minus.background.ignoresSafeArea())
        .presentationSizing(.fitted)
        .interactiveDismissDisabled(viewModel.activePeriod == nil)
        .task {
            await viewModel.refreshCarryOverPreview()
        }
        .alert(String(localized: "Error"), isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button(String(localized: "OK")) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .confirmationDialog(
            String(localized: "Carry over remaining balance?"),
            isPresented: $viewModel.showCarryOverPrompt,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Yes, add \(carryOverAmountText)")) {
                Task { await confirmCarryOver(include: true) }
            }
            Button(String(localized: "No, discard it")) {
                Task { await confirmCarryOver(include: false) }
            }
        } message: {
            Text(String(localized: "You have \(carryOverAmountText) left from your last period."))
        }
    }

    /// Dismisses on its own rather than relying on `showNewBudgetSheet`: this
    /// sheet is also presented from the details sheet's edit button, which owns
    /// a different flag and would otherwise stay open after a successful apply.
    private func apply() async {
        if isEditing {
            await viewModel.applyBudgetEdits()
        } else {
            await viewModel.applyNewBudget()
        }
        guard viewModel.errorMessage == nil, !viewModel.showCarryOverPrompt else { return }
        dismiss()
    }

    private func confirmCarryOver(include: Bool) async {
        await viewModel.confirmCarryOver(include: include)
        guard viewModel.errorMessage == nil else { return }
        dismiss()
    }

    // MARK: - Step 1: the period

    private var periodStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    Text(isEditing
                         ? String(localized: "Edit budget")
                         : String(localized: "New Budget Period"))
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.minus.textPrimary)
                        .padding(.top, 16)

                    TextField("0.00", text: $viewModel.formBudgetAmount)
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.minus.textPrimary)
                        .onChange(of: viewModel.formBudgetAmount) { _, newValue in
                            let raw = CurrencyInputFormatter.stripFormatting(newValue)
                            let formatted = CurrencyInputFormatter.format(raw)
                            if formatted != newValue {
                                viewModel.formBudgetAmount = formatted
                            }
                        }

                    if !isEditing, viewModel.previousPeriod != nil {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                viewModel.applyPreviousValues()
                            }
                        } label: {
                            Label(String(localized: "Previous values"), systemImage: "arrow.trianglehead.2.clockwise")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Color.minus.textPrimary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .overlay {
                                    Capsule().stroke(Color.minus.textSecondary.opacity(0.4), lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                    }

                    if let bannerText = carryOverBannerText {
                        CarryOverInfoBanner(text: bannerText)
                    }

                    VStack(spacing: 0) {
                        durationRow

                        rowDivider

                        currencyRow

                        rowDivider

                        openPeriodRow
                    }
                    .background(Color.minus.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(20)
            }

            Button {
                // An open budget only tracks its balance, so there is no
                // behaviour to choose and the form ends here.
                if viewModel.formIsOpenPeriod {
                    Task { await apply() }
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) { viewModel.formStep = 1 }
                }
            } label: {
                Text(viewModel.formIsOpenPeriod ? String(localized: "Apply") : String(localized: "Next"))
                    .font(.system(size: 18, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(Color.minus.primaryAction)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    /// The system `Divider` all but disappears on `surface` in dark mode.
    private var rowDivider: some View {
        Rectangle()
            .fill(Color.minus.textSecondary.opacity(0.35))
            .frame(height: 1)
            .padding(.horizontal, 16)
    }

    private var openPeriodRow: some View {
        HStack(spacing: 14) {
            rowIcon("infinity")

            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "Open budget"))
                    .font(.system(size: 17))
                    .foregroundStyle(Color.minus.textPrimary)

                Text(String(localized: "No end date — it keeps running, and the history groups by month."))
                    .font(.system(size: 13))
                    .foregroundStyle(Color.minus.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: Binding(
                get: { viewModel.formIsOpenPeriod },
                set: { newValue in
                    withAnimation(.easeInOut(duration: 0.2)) { viewModel.formIsOpenPeriod = newValue }
                }
            ))
            .labelsHidden()
            .tint(Color.minus.primaryAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var durationRow: some View {
        HStack(spacing: 14) {
            rowIcon("calendar")

            VStack(alignment: .leading, spacing: 8) {
                Text(viewModel.formIsOpenPeriod
                     ? String(localized: "Starts")
                     : String(localized: "Duration"))
                    .font(.system(size: 15))
                    .foregroundStyle(Color.minus.textSecondary)

                // Stacked: side by side they leave the chip no room on iPhone.
                DatePicker(String(localized: "Starts"), selection: $viewModel.formStartDate, displayedComponents: .date)
                    .labelsHidden()

                // An open budget has no second date to pick.
                if !viewModel.formIsOpenPeriod {
                    DatePicker(String(localized: "Ends"), selection: $viewModel.formEndDate, displayedComponents: .date)
                        .labelsHidden()
                }
            }

            Spacer(minLength: 8)

            Text(durationChipText)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.minus.textPrimary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.minus.primaryAction.opacity(0.25))
                .clipShape(Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var durationChipText: String {
        if viewModel.formIsOpenPeriod { return String(localized: "No end") }
        return viewModel.formDurationDays == 1
            ? String(localized: "1 day")
            : String(localized: "\(viewModel.formDurationDays) days")
    }

    private var currencyRow: some View {
        Menu {
            ForEach(Currency.all) { currency in
                Button {
                    viewModel.formCurrency = currency
                } label: {
                    HStack {
                        Text("\(currency.symbol) \(currency.code)")
                        if viewModel.formCurrency == currency {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 14) {
                rowIcon("dollarsign.circle")

                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Base currency"))
                        .font(.system(size: 15))
                        .foregroundStyle(Color.minus.textSecondary)

                    Text(viewModel.formCurrency.name)
                        .font(.system(size: 17))
                        .foregroundStyle(Color.minus.textPrimary)
                }

                Spacer(minLength: 8)

                Text("\(viewModel.formCurrency.code) (\(viewModel.formCurrency.symbol))")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.minus.textSecondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.minus.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    private func rowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 18))
            .foregroundStyle(Color.minus.primaryAction)
            .frame(width: 40, height: 40)
            .background(Color.minus.primaryAction.opacity(0.18))
            .clipShape(Circle())
    }

    // MARK: -

    private var carryOverAmountText: String {
        formattedAmount(viewModel.pendingCarryOverAmount)
    }

    private func formattedAmount(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        let formatted = formatter.string(from: amount as NSDecimalNumber) ?? "0"
        return "\(viewModel.formCurrency.symbol)\(formatted)"
    }

    private var carryOverBannerText: String? {
        guard !isEditing, let preview = viewModel.carryOverPreview else { return nil }
        let amountText = formattedAmount(preview.amount)

        switch preview.strategy {
        case .SPLIT_EQUALLY:
            return String(localized: "\(amountText) left over from your last period will be spread across every day of this one.")
        case .ADD_TO_FIRST_DAY:
            return String(localized: "\(amountText) left over from your last period will be added to day one of this one.")
        case .ASK_ALWAYS:
            return String(localized: "You have \(amountText) left over from your last period. You'll be asked whether to add or discard it.")
        }
    }
}

extension RemainingBudgetStrategy {
    var displayName: String {
        switch self {
        case .SPLIT_EQUALLY: return String(localized: "Spread across all days")
        case .ADD_TO_FIRST_DAY: return String(localized: "Add to first day")
        case .ASK_ALWAYS: return String(localized: "Ask always")
        }
    }
}
