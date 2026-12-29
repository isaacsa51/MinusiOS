//
//  PlannedExpensesTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct PeriodCalendarLayoutTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 1
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func splitsAPeriodIntoMonthsKeepingOnlyTheWeeksItTouches() {
        // Sunday 27 December to Wednesday 6 January.
        let layout = PeriodCalendarLayout(
            start: date(2026, 12, 27), end: date(2027, 1, 6), calendar: calendar
        )
        let months = layout.months

        #expect(months.map(\.id) == [date(2026, 12, 1), date(2027, 1, 1)])

        // One December week: five days in the period, two that are January's.
        #expect(months[0].slots.count == 7)
        #expect(inside(months[0]).count == 5)
        #expect(outside(months[0]).isEmpty)

        // Two January weeks: 1–6 count, 7–9 are drawn but outside.
        #expect(months[1].slots.count == 14)
        #expect(inside(months[1]) == (1...6).map { date(2027, 1, $0) })
        #expect(outside(months[1]) == (7...9).map { date(2027, 1, $0) })
    }

    @Test func weeksRunAcrossTheMonthBoundary() {
        let layout = PeriodCalendarLayout(
            start: date(2026, 12, 29), end: date(2027, 1, 6), calendar: calendar
        )

        #expect(layout.weeks.count == 2)
        #expect(layout.weeks[0].first == date(2026, 12, 27))
        #expect(layout.weeks[0].last == date(2027, 1, 2))
    }

    @Test func aDateOutsideThePeriodOpensTheNearestWeek() {
        let layout = PeriodCalendarLayout(
            start: date(2026, 12, 1), end: date(2026, 12, 31), calendar: calendar
        )

        #expect(layout.weekIndex(containing: date(2026, 11, 1)) == 0)
        #expect(layout.weekIndex(containing: date(2026, 12, 8)) == 1)
        #expect(layout.weekIndex(containing: date(2027, 3, 1)) == layout.weeks.count - 1)
    }

    @Test func startsTheWeekWhereTheCalendarDoes() {
        var monday = calendar
        monday.firstWeekday = 2
        let layout = PeriodCalendarLayout(
            start: date(2026, 12, 29), end: date(2026, 12, 30), calendar: monday
        )

        #expect(layout.weeks == [(28...31).map { date(2026, 12, $0) } + (1...3).map { date(2027, 1, $0) }])
    }

    private func inside(_ month: PeriodCalendarLayout.Month) -> [Date] {
        month.slots.compactMap { if case .inside(let day) = $0 { day } else { nil } }
    }

    private func outside(_ month: PeriodCalendarLayout.Month) -> [Date] {
        month.slots.compactMap { if case .outside(let day) = $0 { day } else { nil } }
    }
}

@MainActor
struct PlannedExpensesViewModelTests {
    private let transactions = InMemoryTransactionRepository()
    private let periods = InMemoryPeriodRepository()

    private func charge(_ name: String, _ amount: Decimal, inDays days: Int) -> Transaction {
        let start = Calendar.current.date(
            byAdding: .day, value: days, to: Calendar.current.startOfDay(for: Date())
        )!
        return Transaction(
            id: UUID(), amount: amount, createdAt: start, clientGeneratedId: UUID().uuidString,
            periodId: UUID(), recurrentFrequency: .WEEKLY,
            categoryId: UUID(), categoryName: name
        )
    }

    private func makeViewModel() -> SubscriptionsViewModel {
        SubscriptionsViewModel(
            transactionRepo: transactions,
            periodRepo: periods,
            categoryRepo: InMemoryCategoryRepository(),
            occurrenceRepo: InMemoryRecurrentOccurrenceRepository()
        )
    }

    @Test func groupsChargesByCategoryBiggestFirst() async throws {
        let small = charge("music", 100, inDays: 1)
        let big = charge("streaming", 250, inDays: 2)
        let viewModel = makeViewModel()

        let shares = viewModel.categoryShares(of: [small, big, small].map {
            SubscriptionCharge(transaction: $0, date: $0.createdAt, status: .pending)
        })

        #expect(shares.map(\.name) == ["streaming", "music"])
        #expect(shares.map(\.amount) == [250, 200])
    }

    @Test func deletingAChargeTakesItOffTheScreen() async throws {
        let kept = charge("music", 100, inDays: 1)
        let removed = charge("streaming", 250, inDays: 2)
        try await transactions.save(transaction: kept)
        try await transactions.save(transaction: removed)

        let viewModel = makeViewModel()
        await viewModel.load()
        #expect(viewModel.overview.dueSoon.count == 2)

        await viewModel.delete(removed)

        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.overview.dueSoon.map(\.transaction.id) == [kept.id])
    }

    @Test func showsCentsInFullOrNotAtAll() {
        let viewModel = makeViewModel()

        #expect(viewModel.amountText(120).hasSuffix("120"))
        #expect(viewModel.amountText(Decimal(string: "519.6")!).hasSuffix("60"))
    }
}
