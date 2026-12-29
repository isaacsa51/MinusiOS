//
//  PlannedCalendarViews.swift
//  minus
//

import SwiftUI

/// The three ways of looking at what the period has planned.
enum PlannedViewMode: CaseIterable, Identifiable {
    case period, week, category

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .period: return "Whole period"
        case .week: return "Weekly"
        case .category: return "Category"
        }
    }
}

private let accessibleDate = Date.FormatStyle.dateTime.day().month(.wide)

/// The whole period as a calendar, with a dot per charge.
struct PlannedPeriodCalendar: View {
    let viewModel: SubscriptionsViewModel
    let onSelectDay: (Date) -> Void

    var body: some View {
        PeriodCalendarGrid(layout: viewModel.calendarLayout) { day, isInPeriod in
            let charges = viewModel.charges(on: day)
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            let isToday = Calendar.current.isDateInToday(day)

            Button { onSelectDay(day) } label: {
                VStack(spacing: 2) {
                    Text(day, format: .dateTime.day())
                        .font(.system(size: 12, weight: isToday ? .bold : .medium))
                        .foregroundStyle(isInPeriod ? Color.minus.textPrimary : Color.minus.textSecondary)
                    OverflowDots(colors: viewModel.dotColors(for: charges), limit: 2, dotSize: 7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background { PlannedDayBackground(shape: shape, isToday: isToday, isInPeriod: isInPeriod) }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlannedDayButtonStyle())
            .disabled(charges.isEmpty)
            .accessibilityLabel(viewModel.accessibilityLabel(for: day, format: accessibleDate))
        }
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// One week at a time, with what it adds up to by category.
struct PlannedWeekCard: View {
    let viewModel: SubscriptionsViewModel
    let onSelectDay: (Date) -> Void

    @State private var weekIndex: Int
    private let weeks: [[Date]]

    init(viewModel: SubscriptionsViewModel, onSelectDay: @escaping (Date) -> Void) {
        self.viewModel = viewModel
        self.onSelectDay = onSelectDay
        let layout = viewModel.calendarLayout
        self.weeks = layout.weeks
        self._weekIndex = State(initialValue: layout.weekIndex(containing: Date()))
    }

    var body: some View {
        let week = weeks[min(weekIndex, weeks.count - 1)]
        let charges = week.flatMap { viewModel.charges(on: $0) }

        VStack(alignment: .leading, spacing: 16) {
            header(week: week, chargeCount: charges.count)

            HStack(spacing: 4) {
                ForEach(week, id: \.self) { dayPill($0) }
            }

            if !charges.isEmpty {
                Divider()

                HStack {
                    Text("Category distribution")
                        .foregroundStyle(Color.minus.textSecondary)
                    Spacer(minLength: 8)
                    Text("\(viewModel.amountText(charges.reduce(0) { $0 + $1.transaction.amount })) total")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.minus.textPrimary)
                }
                .font(.subheadline)

                CategoryShareBar(shares: viewModel.categoryShares(of: charges))
            }
        }
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func header(week: [Date], chargeCount: Int) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.rangeText(from: week[0], to: week[6]))
                    .font(.headline)
                    .foregroundStyle(Color.minus.textPrimary)
                Text(chargeCount == 1
                     ? String(localized: "1 charge this week")
                     : String(localized: "\(chargeCount) charges this week"))
                    .font(.footnote)
                    .foregroundStyle(Color.minus.textSecondary)
            }
            Spacer(minLength: 8)
            pageButton("chevron.left", label: "Previous week", step: -1)
            pageButton("chevron.right", label: "Next week", step: 1)
        }
    }

    private func pageButton(_ icon: String, label: LocalizedStringKey, step: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { weekIndex += step }
        } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .tint(Color.minus.primaryAction)
        .disabled(!weeks.indices.contains(weekIndex + step))
        .accessibilityLabel(label)
    }

    private func dayPill(_ day: Date) -> some View {
        let charges = viewModel.charges(on: day)
        let isToday = Calendar.current.isDateInToday(day)
        let isInPeriod = viewModel.calendarLayout.contains(day)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return Button { onSelectDay(day) } label: {
            VStack(spacing: 4) {
                Text(day, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: 10, weight: .medium))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.minus.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(day, format: .dateTime.day())
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isInPeriod ? Color.minus.textPrimary : Color.minus.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                OverflowDots(colors: viewModel.dotColors(for: charges))
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background { PlannedDayBackground(shape: shape, isToday: isToday, isInPeriod: isInPeriod) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlannedDayButtonStyle())
        .disabled(charges.isEmpty)
        .accessibilityLabel(viewModel.accessibilityLabel(for: day, format: accessibleDate))
    }
}

/// `.plain` fades disabled buttons, which would make every day without a
/// charge look as if it were outside the period.
private struct PlannedDayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Today is tinted, days in the period are filled, the rest only outlined.
private struct PlannedDayBackground<S: InsettableShape>: View {
    let shape: S
    let isToday: Bool
    let isInPeriod: Bool

    var body: some View {
        if isToday {
            shape.fill(Color.minus.primaryAction.opacity(0.3))
        } else if isInPeriod {
            shape.fill(Color.minus.surfaceSecondary)
        } else {
            shape.strokeBorder(Color.minus.divider, lineWidth: 1)
        }
    }
}
