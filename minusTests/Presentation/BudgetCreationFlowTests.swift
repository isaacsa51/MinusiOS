//
//  BudgetCreationFlowTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

@MainActor
struct BudgetCreationFlowTests {
    private func makeViewModel(
        periodRepo: InMemoryPeriodRepository = InMemoryPeriodRepository(),
        txRepo: InMemoryTransactionRepository = InMemoryTransactionRepository()
    ) -> BudgetPeriodViewModel {
        BudgetPeriodViewModel(
            periodRepo: periodRepo,
            transactionRepo: txRepo,
            occurrenceRepo: InMemoryRecurrentOccurrenceRepository(),
            splitModePreferenceRepo: UserDefaultsSplitModePreferenceRepository(
                defaults: UserDefaults(suiteName: UUID().uuidString)!
            ),
            reservedChargesPreferenceRepo: UserDefaultsReservedChargesPreferenceRepository(
                defaults: UserDefaults(suiteName: UUID().uuidString)!
            )
        )
    }

    /// Exactly what the two-step sheet does: fill step one, advance, pick a
    /// behaviour, tap Apply.
    @Test func applyCreatesThePeriodFromTheTwoStepForm() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let vm = makeViewModel(periodRepo: periodRepo)

        vm.formBudgetAmount = "8,027.00"
        vm.formStartDate = Date()
        vm.formEndDate = Calendar.current.date(byAdding: .day, value: 14, to: Date())!
        vm.formStep = 1
        vm.formRemainingStrategy = .SPLIT_EQUALLY
        vm.formDailyBudgetMode = .CARRY_OVER

        await vm.applyNewBudget()

        #expect(vm.errorMessage == nil)
        #expect(vm.activePeriod != nil)
        #expect(vm.showNewBudgetSheet == false)

        let saved = try await periodRepo.getAllPeriods()
        #expect(saved.count == 1)
        #expect(saved.first?.totalBudget == 8027)
        #expect(saved.first?.dailyMode == .CARRY_OVER)
    }

    @Test func applyWithAnExistingPeriodStillCreatesTheNextOne() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()

        let existing = PeriodKey(
            id: UUID(), startDate: Calendar.current.date(byAdding: .day, value: -10, to: Date())!,
            endDate: Calendar.current.date(byAdding: .day, value: 4, to: Date())!,
            mappingNode: .activeBucket, totalBudget: 5000, currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .biweekly, daysInPeriod: 15
        )
        try await periodRepo.save(period: existing)

        let vm = makeViewModel(periodRepo: periodRepo, txRepo: txRepo)
        vm.formBudgetAmount = "1,000.00"
        vm.formStartDate = Date()
        vm.formEndDate = Calendar.current.date(byAdding: .day, value: 14, to: Date())!
        vm.formStep = 1

        await vm.applyNewBudget()

        #expect(vm.errorMessage == nil)
        #expect(try await periodRepo.getAllPeriods().count == 2)
    }

    @Test func applyAfterAnAskAlwaysPeriodRoutesThroughTheCarryOverPrompt() async throws {
        let periodRepo = InMemoryPeriodRepository()

        let existing = PeriodKey(
            id: UUID(), startDate: Calendar.current.date(byAdding: .day, value: -10, to: Date())!,
            endDate: Calendar.current.date(byAdding: .day, value: 4, to: Date())!,
            mappingNode: .activeBucket, totalBudget: 5000, currency: "MXN",
            remainingStrategy: .ASK_ALWAYS, periodType: .biweekly, daysInPeriod: 15
        )
        try await periodRepo.save(period: existing)

        let vm = makeViewModel(periodRepo: periodRepo)
        vm.formBudgetAmount = "1,000.00"
        vm.formStep = 1

        await vm.applyNewBudget()

        // Nothing is created yet — the sheet has to ask first.
        #expect(vm.showCarryOverPrompt == true)
        #expect(try await periodRepo.getAllPeriods().count == 1)

        await vm.confirmCarryOver(include: true)
        #expect(try await periodRepo.getAllPeriods().count == 2)
    }

    @Test func theFormReturnsToStepOneAfterCreating() async throws {
        let vm = makeViewModel()
        vm.formBudgetAmount = "500"
        vm.formStep = 1

        await vm.applyNewBudget()

        #expect(vm.activePeriod != nil)
        #expect(vm.formStep == 0)
    }

    @Test func theRequestedDurationIsTheDurationYouGet() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let vm = makeViewModel(periodRepo: periodRepo)

        let start = Calendar.current.startOfDay(for: Date())
        vm.formBudgetAmount = "8,027.00"
        vm.formStartDate = start
        vm.formEndDate = Calendar.current.date(byAdding: .day, value: 14, to: start)!

        await vm.applyNewBudget()

        let saved = try await periodRepo.getAllPeriods().first
        #expect(saved?.daysInPeriod == 15)
        // daysInPeriod and endDate have to describe the same window.
        #expect(Calendar.current.isDate(
            saved!.effectiveEndDate,
            inSameDayAs: Calendar.current.date(byAdding: .day, value: 14, to: start)!
        ))
    }

    @Test func anInvalidAmountSendsTheUserBackToTheFieldItIsIn() async throws {
        let vm = makeViewModel()
        vm.formBudgetAmount = ""
        vm.formStep = 1

        await vm.applyNewBudget()

        #expect(vm.errorMessage != nil)
        #expect(vm.formStep == 0)
        #expect(vm.activePeriod == nil)
    }

    @Test func thePillShowsTheAllowanceRightAfterCreating() async throws {
        let vm = makeViewModel()
        let start = Calendar.current.startOfDay(for: Date())
        vm.formBudgetAmount = "10,000.00"
        vm.formStartDate = start
        vm.formEndDate = Calendar.current.date(byAdding: .day, value: 15, to: start)!

        await vm.applyNewBudget()

        #expect(vm.splitBudget == 625)
        #expect(vm.isExceeded == false)
    }

    @Test func editingOnlyTheDatesKeepsTheBudgetAndThePeriod() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let vm = makeViewModel(periodRepo: periodRepo)
        let start = Calendar.current.startOfDay(for: Date())
        vm.formBudgetAmount = "10,000.00"
        vm.formStartDate = start
        vm.formEndDate = Calendar.current.date(byAdding: .day, value: 4, to: start)!
        await vm.applyNewBudget()
        let originalId = vm.activePeriod?.id

        vm.populateFormFromActivePeriod()
        vm.formEndDate = Calendar.current.date(byAdding: .day, value: 14, to: start)!
        await vm.applyBudgetEdits()

        let saved = try await periodRepo.getAllPeriods()
        #expect(saved.count == 1)
        #expect(saved.first?.id == originalId)
        #expect(saved.first?.totalBudget == 10000)
        #expect(saved.first?.daysInPeriod == 15)
        #expect(vm.isExceeded == false)
    }

    @Test func aPeriodIsEndingFromThreeDaysOutUntilItsLastDay() {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let period = PeriodKey(
            id: UUID(), startDate: start,
            endDate: calendar.date(byAdding: .day, value: 15, to: start)!,
            mappingNode: .activeBucket, totalBudget: 10000, currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .monthly, daysInPeriod: 16
        )
        func ending(onDay offset: Int) -> Bool {
            period.isEnding(asOf: calendar.date(byAdding: .day, value: offset, to: start)!)
        }

        #expect(ending(onDay: 0) == false)
        #expect(ending(onDay: 11) == false)
        #expect(ending(onDay: 12))
        #expect(ending(onDay: 13))
        #expect(ending(onDay: 15))
    }

    /// Midnight at the start of today is what "Previous values" fills in for a
    /// one-day period, and it used to be over before it began.
    @Test func aPeriodEndingTodayRunsUntilTheEndOfToday() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let vm = makeViewModel(periodRepo: periodRepo)
        let today = Calendar.current.startOfDay(for: Date())
        vm.formBudgetAmount = "500"
        vm.formStartDate = today
        vm.formEndDate = today

        await vm.applyNewBudget()

        #expect(vm.activePeriod?.endDate == PeriodKey.endOfDay(today))
        #expect(vm.activePeriod?.daysInPeriod == 1)
        #expect(try await periodRepo.getActivePeriod() != nil)
    }

    @Test func aRunningPeriodSavedWithATimeIsExtendedToTheEndOfItsLastDay() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let lastDay = Calendar.current.startOfDay(
            for: Calendar.current.date(byAdding: .day, value: 4, to: Date())!
        )
        let existing = PeriodKey(
            id: UUID(), startDate: Calendar.current.date(byAdding: .day, value: -10, to: Date())!,
            endDate: lastDay, mappingNode: .activeBucket, totalBudget: 5000, currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .monthly, daysInPeriod: 15
        )
        try await periodRepo.save(period: existing)

        let vm = makeViewModel(periodRepo: periodRepo)
        await vm.checkActivePeriod()

        #expect(vm.activePeriod?.id == existing.id)
        #expect(vm.activePeriod?.endDate == PeriodKey.endOfDay(lastDay))
    }

    // MARK: - Open budget

    @Test func anOpenBudgetIgnoresTheBehaviourLeftInTheForm() async throws {
        let periodRepo = InMemoryPeriodRepository()
        let vm = makeViewModel(periodRepo: periodRepo)
        vm.formBudgetAmount = "1,000.00"
        vm.formIsOpenPeriod = true
        vm.formRemainingStrategy = .ADD_TO_FIRST_DAY
        vm.formDailyBudgetMode = .ASK_ME

        await vm.applyNewBudget()

        let saved = try await periodRepo.getAllPeriods().first
        #expect(saved?.periodType == .open)
        #expect(saved?.endDate == nil)
        #expect(saved?.dailyMode == .DYNAMIC)
        #expect(saved?.remainingStrategy == .ASK_ALWAYS)
    }

    /// The balance is the total less everything spent, days in or not: earlier
    /// spending used to be taken off twice, and a day-one lump vanished.
    @Test(arguments: DailyBudgetMode.allCases, [1, 30])
    func anOpenBudgetShowsItsBalanceWhateverTheMode(mode: DailyBudgetMode, days: Int) async throws {
        let calendar = Calendar.current
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        let period = PeriodKey(
            id: UUID(), startDate: calendar.date(byAdding: .day, value: -5, to: Date())!,
            endDate: nil, mappingNode: .activeBucket, totalBudget: 1000, currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .open, daysInPeriod: days,
            carryOverAmount: 100, dailyMode: mode
        )
        try await periodRepo.save(period: period)
        for (offset, amount, isIncome) in [(-3, 200, false), (-1, 50, true), (0, 30, false)] as [(Int, Decimal, Bool)] {
            try await txRepo.save(transaction: Transaction(
                id: UUID(), amount: amount,
                createdAt: calendar.date(byAdding: .day, value: offset, to: Date())!,
                clientGeneratedId: UUID().uuidString, periodId: period.id,
                categoryId: UUID(), categoryName: nil, isIncome: isIncome
            ))
        }

        let vm = makeViewModel(periodRepo: periodRepo, txRepo: txRepo)
        await vm.checkActivePeriod()
        await vm.loadSpending()

        #expect(vm.splitBudget == 1000)
        #expect(vm.splitBudget - vm.spentInSplit == 820)
        #expect(!vm.hasPendingSurplusDecision)
        #expect(vm.budgetFormula?.fractionTitle == nil)
    }

    // MARK: - Money in and out

    @Test func incomeAndExpensesAreTotalledApart() async throws {
        let calendar = Calendar.current
        let periodRepo = InMemoryPeriodRepository()
        let txRepo = InMemoryTransactionRepository()
        let period = PeriodKey(
            id: UUID(), startDate: calendar.date(byAdding: .day, value: -5, to: Date())!,
            endDate: nil, mappingNode: .activeBucket, totalBudget: 1000, currency: "MXN",
            remainingStrategy: .SPLIT_EQUALLY, periodType: .open, daysInPeriod: 1
        )
        try await periodRepo.save(period: period)
        for (offset, amount, isIncome) in [(-3, 200, false), (-3, 20, false), (-1, 50, true), (0, 30, false)] as [(Int, Decimal, Bool)] {
            try await txRepo.save(transaction: Transaction(
                id: UUID(), amount: amount,
                createdAt: calendar.date(byAdding: .day, value: offset, to: Date())!,
                clientGeneratedId: UUID().uuidString, periodId: period.id,
                categoryId: UUID(), categoryName: nil, isIncome: isIncome
            ))
        }

        let vm = makeViewModel(periodRepo: periodRepo, txRepo: txRepo)
        await vm.checkActivePeriod()
        await vm.loadSpending()

        #expect(vm.periodIncome.total == 50)
        #expect(vm.periodExpenses.total == 250)
        #expect(vm.periodExpenses.total - vm.periodIncome.total == vm.spentInPeriod)
        // Centred on the biggest day, with the quiet days in between as zeros.
        #expect(vm.periodExpenses.trend == [0, 0, 0, 220, 0, 0, 30])
        #expect(vm.periodExpenses.peakIndex == 3)
    }

    @Test func aPeriodWithoutMovementHasNoGraph() {
        #expect(PeriodFlow.zero.total == 0)
        #expect(PeriodFlow.zero.trend.isEmpty)
        #expect(PeriodFlow.zero.peakIndex == nil)
    }
}
