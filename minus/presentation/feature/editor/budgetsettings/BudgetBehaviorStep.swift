//
//  BudgetBehaviorStep.swift
//  minus
//

import SwiftUI

extension DailyBudgetMode {
    var displayTitle: String {
        switch self {
        case .DYNAMIC: return String(localized: "Rebalanced daily")
        case .CARRY_OVER: return String(localized: "Saved for later")
        case .ASK_ME: return String(localized: "Your call each day")
        case .STATIC: return String(localized: "Same every day")
        }
    }

    var displayDescription: String {
        switch self {
        case .DYNAMIC:
            return String(localized: "Calculates daily based on how you spend. The remaining budget is spread across the remaining days of the period.")
        case .CARRY_OVER:
            return String(localized: "What you don't spend daily is added to the next day as budget and keeps adding up.")
        case .ASK_ME:
            return String(localized: "Every day, you decide what happens to yesterday's unused budget: spread it over the remaining days or carry it over to today. Overspending is always spread over the days left, so the daily amount drops.")
        case .STATIC:
            return String(localized: "Total budget is split equally across all days, regardless of how much you spend or not.")
        }
    }
}

extension RemainingBudgetStrategy {
    /// Short enough for a segmented control.
    var shortTitle: String {
        switch self {
        case .ASK_ALWAYS: return String(localized: "Ask me")
        case .SPLIT_EQUALLY: return String(localized: "Spread all")
        case .ADD_TO_FIRST_DAY: return String(localized: "Day 1 lump")
        }
    }

    var explanation: String {
        switch self {
        case .ASK_ALWAYS:
            return String(localized: "You'll be asked what to do with the leftover when the next period starts.")
        case .SPLIT_EQUALLY:
            return String(localized: "Leftover is split evenly across every day of the next period.")
        case .ADD_TO_FIRST_DAY:
            return String(localized: "Leftover is added in full to the first day of the next period.")
        }
    }
}

/// Second step of budget creation: what happens to leftover money, and how the
/// daily amount is worked out.
struct BudgetBehaviorStep: View {
    @Bindable var viewModel: BudgetPeriodViewModel
    let onBack: () -> Void
    let onApply: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Budget behavior"))
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Color.minus.textPrimary)

                        Text(String(localized: "Choose what happens to leftover money and how your daily amount is calculated."))
                            .font(.subheadline)
                            .foregroundStyle(Color.minus.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(String(localized: "End of period surplus"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color.minus.primaryAction)

                        Picker(String(localized: "End of period surplus"), selection: $viewModel.formRemainingStrategy) {
                            ForEach(RemainingBudgetStrategy.allCases, id: \.self) { strategy in
                                Text(strategy.shortTitle).tag(strategy)
                            }
                        }
                        .pickerStyle(.segmented)

                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(Color.minus.textSecondary)

                            Text(viewModel.formRemainingStrategy.explanation)
                                .font(.subheadline)
                                .foregroundStyle(Color.minus.textPrimary)

                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(Color.minus.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(String(localized: "Daily amount"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color.minus.primaryAction)

                        VStack(spacing: 8) {
                            ForEach(DailyBudgetMode.allCases) { mode in
                                modeCard(mode)
                            }
                        }
                    }
                }
                .padding(20)
            }

            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 56)
                        .padding(.vertical, 18)
                        .background(Color.minus.surfaceSecondary)
                        .foregroundStyle(Color.minus.textPrimary)
                        .clipShape(Capsule())
                }
                .accessibilityLabel(String(localized: "Back"))

                Button(action: onApply) {
                    Text(String(localized: "Apply"))
                        .font(.system(size: 18, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Color.minus.primaryAction)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    private func modeCard(_ mode: DailyBudgetMode) -> some View {
        let isSelected = viewModel.formDailyBudgetMode == mode

        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                viewModel.formDailyBudgetMode = mode
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(mode.displayTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.minus.textPrimary)

                Text(mode.displayDescription)
                    .font(.subheadline)
                    .foregroundStyle(Color.minus.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(isSelected ? Color.minus.primaryAction.opacity(0.22) : Color.minus.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? Color.minus.primaryAction.opacity(0.6) : .clear, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
