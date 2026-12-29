//
//  PeriodCalendarGrid.swift
//  minus
//

import SwiftUI

/// How a budget period falls on the calendar: its months as grids of day
/// slots, and its weeks as runs of seven days.
struct PeriodCalendarLayout {
    enum Slot {
        /// Belongs to a neighbouring month, so nothing is drawn.
        case blank
        /// In this month, but before the period starts or after it ends.
        case outside(Date)
        case inside(Date)
    }

    struct Month: Identifiable {
        let id: Date
        let slots: [Slot]
    }

    let start: Date
    let end: Date
    let calendar: Calendar

    init(start: Date, end: Date, calendar: Calendar = .current) {
        self.start = calendar.startOfDay(for: start)
        self.end = max(calendar.startOfDay(for: start), calendar.startOfDay(for: end))
        self.calendar = calendar
    }

    func contains(_ day: Date) -> Bool { day >= start && day <= end }

    /// Only the weeks the period touches; the rest of the month is left out.
    var months: [Month] {
        var months: [Month] = []
        var cursor = start

        while let interval = calendar.dateInterval(of: .month, for: cursor), interval.start <= end {
            let lastOfMonth = day(-1, from: interval.end)
            let slots = weeks(from: max(start, interval.start), through: min(end, lastOfMonth))
                .flatMap { $0 }
                .map { day -> Slot in
                    guard day >= interval.start, day <= lastOfMonth else { return .blank }
                    return contains(day) ? .inside(day) : .outside(day)
                }
            months.append(Month(id: interval.start, slots: slots))
            cursor = interval.end
        }
        return months
    }

    var weeks: [[Date]] { weeks(from: start, through: end) }

    /// The week holding `date`, or the nearest one when it falls outside.
    func weekIndex(containing date: Date) -> Int {
        let weeks = weeks
        let day = calendar.startOfDay(for: date)
        return weeks.lastIndex { ($0.first ?? .distantFuture) <= day } ?? 0
    }

    private func weeks(from first: Date, through last: Date) -> [[Date]] {
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var weeks: [[Date]] = []
        var weekStart = day(-offset, from: first)
        while weekStart <= last {
            weeks.append((0..<7).map { day($0, from: weekStart) })
            weekStart = day(7, from: weekStart)
        }
        return weeks
    }

    private func day(_ offset: Int, from date: Date) -> Date {
        calendar.date(byAdding: .day, value: offset, to: date)
            ?? date.addingTimeInterval(Double(offset) * 86_400)
    }
}

/// A period drawn as month grids. The caller decides what a day looks like;
/// this owns the month names, the weekday row and where each day sits.
struct PeriodCalendarGrid<DayContent: View>: View {
    let layout: PeriodCalendarLayout
    /// The day, and whether it falls inside the period.
    @ViewBuilder let dayContent: (Date, Bool) -> DayContent

    private static var monthFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "LLLL"
        return formatter
    }

    private var weekdaySymbols: [String] {
        let symbols = DateFormatter().veryShortStandaloneWeekdaySymbols ?? []
        let shift = layout.calendar.firstWeekday - 1
        return Array(symbols.dropFirst(shift) + symbols.prefix(shift))
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        let formatter = Self.monthFormatter

        VStack(alignment: .leading, spacing: 20) {
            ForEach(layout.months) { month in
                VStack(alignment: .leading, spacing: 12) {
                    Text(formatter.string(from: month.id))
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.minus.textPrimary)
                        .accessibilityAddTraits(.isHeader)

                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                            Text(symbol)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.minus.textSecondary)
                        }
                    }
                    .accessibilityHidden(true)

                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(month.slots.enumerated()), id: \.offset) { _, slot in
                            switch slot {
                            case .blank:
                                Color.clear.aspectRatio(1, contentMode: .fit)
                            case .outside(let day):
                                dayContent(day, false)
                            case .inside(let day):
                                dayContent(day, true)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }
}
