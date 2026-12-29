//
//  PlannedChargeViews.swift
//  minus
//

import SwiftUI

/// Who, when and how much — the line every planned charge starts with.
struct PlannedChargeSummary: View {
    let name: String
    let detail: String
    let amount: String
    let color: Color
    var isStruckThrough = false

    var body: some View {
        HStack(spacing: 12) {
            InitialAvatar(name: name, color: color)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(Color.minus.textPrimary)
                    .lineLimit(1)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.minus.textSecondary)
            }

            Spacer(minLength: 8)

            Text(amount)
                .font(.headline)
                .foregroundStyle(isStruckThrough ? Color.minus.textSecondary : Color.minus.textPrimary)
                .strikethrough(isStruckThrough)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Settling an occurrence one way or the other.
struct ResolveChargeButtons: View {
    let onMarkPaid: () -> Void
    let onSkip: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button("Mark paid", action: onMarkPaid)
                .buttonStyle(PlannedActionButtonStyle(kind: .prominent))
            Button("Skip", action: onSkip)
                .buttonStyle(PlannedActionButtonStyle(kind: .secondary))
        }
    }
}

/// A planned charge with everything that can be done about it.
struct PlannedChargeCard: View {
    let name: String
    let detail: String
    let amount: String
    let color: Color
    let onMarkPaid: () -> Void
    let onSkip: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 12) {
            PlannedChargeSummary(name: name, detail: detail, amount: amount, color: color)

            Divider()

            // Two rows once the text is too big to share one with the icons.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ResolveChargeButtons(onMarkPaid: onMarkPaid, onSkip: onSkip)
                HStack(spacing: 8) {
                    Button(action: onEdit) { Image(systemName: "pencil") }
                        .buttonStyle(PlannedActionButtonStyle(kind: .icon))
                        .accessibilityLabel("Edit")
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                        .buttonStyle(PlannedActionButtonStyle(kind: .destructiveIcon))
                        .accessibilityLabel("Delete")
                }
            }
        }
        .padding(16)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Capsules and circles, all at least 44 points tall.
struct PlannedActionButtonStyle: ButtonStyle {
    enum Kind { case prominent, secondary, icon, destructiveIcon }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        let isIcon = kind == .icon || kind == .destructiveIcon

        return configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, isIcon ? 0 : 8)
            .frame(minWidth: 44, maxWidth: isIcon ? 44 : .infinity, minHeight: 44)
            .foregroundStyle(foreground)
            .background(background)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }

    private var foreground: Color {
        switch kind {
        case .prominent: return .white
        case .secondary, .icon: return Color.minus.textPrimary
        case .destructiveIcon: return Color.minus.destructive
        }
    }

    private var background: Color {
        switch kind {
        case .prominent: return Color.minus.primaryAction
        case .secondary, .icon: return Color.primary.opacity(0.08)
        case .destructiveIcon: return Color.minus.destructive.opacity(0.15)
        }
    }
}

/// What falls on one day, opened from either calendar.
struct PlannedDaySheet: View {
    let viewModel: SubscriptionsViewModel
    let day: Date

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(viewModel.charges(on: day)) { charge in
                        VStack(spacing: 12) {
                            PlannedChargeSummary(
                                name: viewModel.name(of: charge.transaction),
                                detail: detail(for: charge),
                                amount: viewModel.amountText(charge.transaction.amount),
                                color: viewModel.color(for: charge.transaction),
                                isStruckThrough: charge.status == .skipped
                            )
                            // Later occurrences wait their turn: the list
                            // already offers the next one that's due.
                            if charge.status == .pending, Calendar.current.isDateInToday(day) {
                                ResolveChargeButtons {
                                    Task { await viewModel.markPaid(charge.transaction, occurrenceDate: day) }
                                } onSkip: {
                                    Task { await viewModel.skip(charge.transaction, occurrenceDate: day) }
                                }
                            }
                        }
                        .padding(16)
                        .background(Color.minus.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(Color.minus.background.ignoresSafeArea())
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func detail(for charge: SubscriptionCharge) -> String {
        switch charge.status {
        case .paid: return String(localized: "Paid")
        case .skipped: return String(localized: "Skipped")
        case .pending:
            return Calendar.current.isDateInToday(day)
                ? String(localized: "Due today")
                : (charge.transaction.recurrentFrequency?.displayName ?? "")
        }
    }
}
