//
//  SpendingHeatmapCalendar.swift
//  minus
//

import SwiftUI

struct SpendingHeatmapCalendar: View {
    let period: PeriodKey
    let dailyTotals: [DailyTotal]
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// How much the most expensive day stands out. Days are far bigger on an
    /// iPad, where the same proportion would cover its neighbours.
    private var hottestDayScale: CGFloat { horizontalSizeClass == .regular ? 1.08 : 1.3 }

    private static var calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US")
        return cal
    }()

    private static let accessibilityDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMMd")
        return formatter
    }()

    private var amountByDay: [Date: Decimal] {
        Dictionary(uniqueKeysWithValues: dailyTotals.map { (Self.calendar.startOfDay(for: $0.date), $0.amount) })
    }

    private var maxDailyAmount: Decimal {
        dailyTotals.map(\.amount).max() ?? 0
    }

    var body: some View {
        PeriodCalendarGrid(
            layout: PeriodCalendarLayout(
                start: period.startDate, end: period.effectiveEndDate, calendar: Self.calendar
            )
        ) { day, isInPeriod in
            dayCell(day, isInPeriod: isInPeriod)
        }
        .padding(20)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func dayCell(_ day: Date, isInPeriod: Bool) -> some View {
        if !isInPeriod {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.clear)
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    Text("\(Self.calendar.component(.day, from: day))")
                        .font(.system(size: 10, weight: .medium))
                        .italic()
                        .foregroundStyle(Color.minus.textSecondary.opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.minus.divider, lineWidth: 1)
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel(for: day, amount: nil))
        } else {
            let amount = amountByDay[day]
            let isToday = Self.calendar.isDateInToday(day)
            let isHottestDay = maxDailyAmount > 0 && amount == maxDailyAmount

            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(fillColor(for: amount))
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    Text("\(Self.calendar.component(.day, from: day))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(labelColor(for: amount))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(
                            isToday ? Color.minus.textPrimary : Color.minus.divider,
                            lineWidth: isToday ? 2 : 1
                        )
                )
                .scaleEffect(isHottestDay ? hottestDayScale : 1)
                .zIndex(isHottestDay ? 1 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel(for: day, amount: amount))
        }
    }

    private func fillColor(for amount: Decimal?) -> Color {
        guard let amount, maxDailyAmount > 0 else { return Color.minus.surface }
        return .spendingHeat(NSDecimalNumber(decimal: amount / maxDailyAmount).doubleValue)
    }

    private func labelColor(for amount: Decimal?) -> Color {
        amount == nil ? Color.minus.textSecondary : .white
    }

    private func accessibilityLabel(for day: Date, amount: Decimal?) -> String {
        let dateText = Self.accessibilityDateFormatter.string(from: day)
        guard let amount else { return String(localized: "\(dateText), no spending") }
        return String(localized: "\(dateText), spent \("\(amount)")")
    }
}

#Preview {
    let calendar = Calendar.current
    let start = calendar.date(byAdding: .day, value: -9, to: Date())!
    let period = PeriodKey(
        id: UUID(),
        startDate: start,
        endDate: calendar.date(byAdding: .day, value: 20, to: start),
        mappingNode: .activeBucket,
        totalBudget: 3000,
        currency: "USD",
        remainingStrategy: .SPLIT_EQUALLY,
        periodType: .monthly,
        daysInPeriod: 30
    )
    let totals = (0..<10).compactMap { offset -> DailyTotal? in
        guard offset % 3 != 0 else { return nil }
        let date = calendar.date(byAdding: .day, value: offset, to: start)!
        return DailyTotal(date: date, amount: Decimal(Double.random(in: 5...200)))
    }

    return SpendingHeatmapCalendar(period: period, dailyTotals: totals)
        .padding()
        .background(Color.minus.background)
}
