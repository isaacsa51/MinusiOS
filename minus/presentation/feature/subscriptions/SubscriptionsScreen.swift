//
//  SubscriptionsScreen.swift
//  minus
//

import SwiftUI

struct SubscriptionsScreen: View {
    @Environment(\.dependencies) private var dependencies
    @State private var viewModel: SubscriptionsViewModel?

    var body: some View {
        Group {
            if let viewModel {
                if viewModel.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.overview.isEmpty {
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
        .navigationTitle("Subscriptions")
        .navigationBarTitleDisplayMode(.inline)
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
        VStack(spacing: 10) {
            Image(systemName: "repeat")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Color.minus.textSecondary)
            Text("No recurring payments yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.minus.textPrimary)
            Text("Mark an expense as recurring from the numpad and it will show up here.")
                .font(.system(size: 14))
                .foregroundStyle(Color.minus.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func content(_ viewModel: SubscriptionsViewModel) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                heroCard(viewModel)

                if !viewModel.overview.dueSoon.isEmpty {
                    HintTip(
                        icon: "checkmark.circle",
                        text: "Marking a charge paid records the expense for you. Skip it if the money isn't going out this time.",
                        storageKey: HintTipKey.subscriptionsDue
                    )

                    section(String(localized: "Due soon")) {
                        VStack(spacing: 8) {
                            ForEach(viewModel.overview.dueSoon) { charge in
                                DueChargeRow(
                                    viewModel: viewModel,
                                    transaction: charge.transaction,
                                    date: charge.nextChargeDate
                                )
                            }
                        }
                    }
                }

                if !viewModel.overview.chargesByDay.isEmpty {
                    section(String(localized: "This period")) {
                        periodCalendar(viewModel)
                    }
                }

                if !viewModel.overview.upcoming.isEmpty {
                    section(String(localized: "Later on")) {
                        VStack(spacing: 0) {
                            ForEach(viewModel.overview.upcoming) { charge in
                                upcomingRow(viewModel, charge)
                                if charge.id != viewModel.overview.upcoming.last?.id {
                                    Divider().padding(.leading, 16)
                                }
                            }
                        }
                        .background(Color.minus.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }

                frequencyBreakdown(viewModel)
            }
            .padding(16)
        }
    }

    // MARK: - Hero

    private func heroCard(_ viewModel: SubscriptionsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Monthly commitment")
                .font(.subheadline)
                .foregroundStyle(Color.minus.textSecondary)

            Text(viewModel.amountText(viewModel.overview.monthlyTotal))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(Color.minus.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)

            HStack(spacing: 8) {
                chip(
                    viewModel.overview.activeCount == 1
                        ? String(localized: "1 active")
                        : String(localized: "\(viewModel.overview.activeCount) active")
                )

                if let days = viewModel.overview.daysUntilNextCharge {
                    chip(
                        days <= 0
                            ? String(localized: "Next one today")
                            : (days == 1
                               ? String(localized: "Next one tomorrow")
                               : String(localized: "Next one in \(days) days"))
                    )
                }
            }

            if let share = viewModel.committedShare {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: share)
                        .tint(Color.minus.primaryAction)

                    Text("\(viewModel.amountText(viewModel.overview.periodCommittedTotal)) of \(viewModel.amountText(viewModel.overview.periodBudgetTotal)) committed this period")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.minus.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.minus.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.minus.primaryAction.opacity(0.22))
            .clipShape(Capsule())
    }

    // MARK: - Sections

    @ViewBuilder
    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(Color.minus.textSecondary)
                .padding(.horizontal, 4)
            content()
        }
    }

    private func periodCalendar(_ viewModel: SubscriptionsViewModel) -> some View {
        VStack(spacing: 0) {
            ForEach(viewModel.chargeDays) { day in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 2) {
                        Text(Self.dayFormatter.string(from: day.date))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.minus.textPrimary)
                        Text(Self.weekdayFormatter.string(from: day.date))
                            .font(.system(size: 11))
                            .foregroundStyle(Color.minus.textSecondary)
                    }
                    .frame(width: 38)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(day.charges) { charge in
                            HStack(spacing: 8) {
                                statusDot(charge.status)

                                Text(charge.transaction.categoryName ?? String(localized: "Uncategorized"))
                                    .font(.system(size: 15))
                                    .foregroundStyle(Color.minus.textPrimary)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                Text(viewModel.amountText(charge.transaction.amount))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(
                                        charge.status == .skipped
                                            ? Color.minus.textSecondary
                                            : Color.minus.textPrimary
                                    )
                                    .strikethrough(charge.status == .skipped)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if day.id != viewModel.chargeDays.last?.id {
                    Divider().padding(.leading, 66)
                }
            }
        }
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func statusDot(_ status: RecurrentChargeStatus) -> some View {
        Circle()
            .fill(color(for: status))
            .frame(width: 8, height: 8)
    }

    private func color(for status: RecurrentChargeStatus) -> Color {
        switch status {
        case .paid: return Color.minus.primaryAction
        case .skipped: return Color.minus.textSecondary.opacity(0.5)
        case .pending: return Color.minus.expensePill
        }
    }

    private func upcomingRow(_ viewModel: SubscriptionsViewModel, _ charge: UpcomingCharge) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(charge.transaction.categoryName ?? String(localized: "Uncategorized"))
                    .font(.system(size: 16))
                    .foregroundStyle(Color.minus.textPrimary)
                    .lineLimit(1)

                Text(Self.mediumDateFormatter.string(from: charge.nextChargeDate))
                    .font(.system(size: 13))
                    .foregroundStyle(Color.minus.textSecondary)
            }

            Spacer(minLength: 8)

            Text(viewModel.amountText(charge.transaction.amount))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.minus.textPrimary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func frequencyBreakdown(_ viewModel: SubscriptionsViewModel) -> some View {
        let rows = viewModel.frequencyTotals

        if !rows.isEmpty {
            section(String(localized: "Per month, by cycle")) {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        HStack {
                            Text(row.frequency.displayName)
                                .font(.system(size: 15))
                                .foregroundStyle(Color.minus.textPrimary)
                            Spacer()
                            Text(viewModel.amountText(row.amount))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.minus.textPrimary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if row.id != rows.last?.id {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(Color.minus.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: - Formatters

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("d")
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE")
        return f
    }()

    private static let mediumDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()
}

/// A charge that is due now or within the week, with the two things the user
/// can do about it.
private struct DueChargeRow: View {
    let viewModel: SubscriptionsViewModel
    let transaction: Transaction
    let date: Date

    private var isToday: Bool { Calendar.current.isDateInToday(date) }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(transaction.categoryName ?? String(localized: "Uncategorized"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.minus.textPrimary)
                        .lineLimit(1)

                    Text(isToday
                         ? String(localized: "Due today")
                         : Self.dateFormatter.string(from: date))
                        .font(.system(size: 13))
                        .foregroundStyle(isToday ? Color.minus.expensePill : Color.minus.textSecondary)
                }

                Spacer(minLength: 8)

                Text(viewModel.amountText(transaction.amount))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.minus.textPrimary)
            }

            HStack(spacing: 8) {
                Button {
                    Task { await viewModel.markPaid(transaction, occurrenceDate: date) }
                } label: {
                    Text("Mark paid")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.minus.primaryAction)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    Task { await viewModel.skip(transaction, occurrenceDate: date) }
                } label: {
                    Text("Skip")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .overlay {
                            Capsule().stroke(Color.minus.textSecondary.opacity(0.4), lineWidth: 1)
                        }
                        .foregroundStyle(Color.minus.textPrimary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()
}
