//
//  SavingsSettingsViewModelTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

@MainActor
struct SavingsSettingsViewModelTests {
    private let pockets = InMemorySavingsPocketRepository()
    private let preferences: UserDefaultsSavingsPreferencesRepository
    private let mexico = Locale(identifier: "es_MX")
    private let spain = Locale(identifier: "es_ES")

    init() {
        let suite = "savings-settings-\(UUID().uuidString)"
        preferences = UserDefaultsSavingsPreferencesRepository(defaults: UserDefaults(suiteName: suite)!)
    }

    private func makeViewModel() -> SavingsSettingsViewModel {
        SavingsSettingsViewModel(preferencesRepo: preferences, pocketRepo: pockets)
    }

    @Test func committingAGoalStoresItAndCreatesItsPocket() async throws {
        let viewModel = makeViewModel()

        viewModel.commitGoal("12,500.50", locale: mexico)
        await viewModel.pocketSync?.value

        #expect(preferences.getSavingsPreferences().savingsGoalAmount == Decimal(string: "12500.5"))
        #expect(try await pockets.getSavingsPockets().filter(\.isGoalPocket).count == 1)
    }

    @Test func quickChangesShareOneGoalPocket() async throws {
        let viewModel = makeViewModel()

        viewModel.commitGoal("1000", locale: mexico)
        viewModel.setGoalPeriods(3)
        viewModel.commitGoal("2000", locale: mexico)
        await viewModel.pocketSync?.value

        let goals = try await pockets.getSavingsPockets().filter(\.isGoalPocket)
        #expect(goals.map(\.target) == [2000])
    }

    @Test func aBlankClearsTheGoalButNonsenseDoesNot() {
        let viewModel = makeViewModel()
        viewModel.commitGoal("1000", locale: mexico)

        viewModel.commitGoal("abc", locale: mexico)
        #expect(viewModel.preferences.savingsGoalAmount == 1000)

        viewModel.commitGoal("  ", locale: mexico)
        #expect(!viewModel.hasGoal)
    }

    @Test func readsTheDecimalSeparatorOfTheRegion() {
        #expect(GoalAmountText.parse("1.234,5", locale: spain) == .amount(Decimal(string: "1234.5")!))
        #expect(GoalAmountText.parse("1,234.5", locale: mexico) == .amount(Decimal(string: "1234.5")!))
        #expect(GoalAmountText.parse("0", locale: mexico) == .empty)
        #expect(GoalAmountText.parse("1.2.3", locale: mexico) == .invalid)
    }

    @Test func whatIsShownReadsBackAsTheSameAmount() {
        let amount = Decimal(string: "12500.75")!
        for locale in [mexico, spain, Locale(identifier: "fr_FR"), Locale(identifier: "en_US")] {
            let text = GoalAmountText.text(for: amount, locale: locale)
            #expect(GoalAmountText.parse(text, locale: locale) == .amount(amount))
        }
    }

    @Test func aCustomSplitAlwaysAddsUpToTheBudget() {
        let viewModel = makeViewModel()
        viewModel.selectPreset(.custom)

        for savings in stride(from: 0, through: 100, by: 5) {
            viewModel.setSavingsPct(savings)
            let split = viewModel.preferences
            #expect(split.needsPct + split.wantsPct + split.savingsPct == 100)
        }
    }
}
