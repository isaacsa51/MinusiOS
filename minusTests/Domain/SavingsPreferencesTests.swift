//
//  SavingsPreferencesTests.swift
//  minusTests
//

import Testing
import Foundation
@testable import minus

struct SavingsPreferencesTests {
    @Test func theDefaultIsTheClassicSplit() {
        let preferences = SavingsPreferences.default
        #expect(preferences.preset == .balanced)
        #expect(preferences.needsPct == 50)
        #expect(preferences.wantsPct == 30)
        #expect(preferences.savingsPct == 20)
        #expect(preferences.spendingCeilingPct == 80)
    }

    @Test func pickingAPresetTakesItsPercentagesAndKeepsTheGoal() {
        let withGoal = SavingsPreferences(
            preset: .balanced, savingsGoalAmount: 12000, savingsGoalMonths: 6
        )

        let aggressive = withGoal.applying(.aggressiveSaver)

        #expect(aggressive.savingsPct == 40)
        #expect(aggressive.needsPct == 40)
        #expect(aggressive.wantsPct == 20)
        // The split and the goal are configured separately.
        #expect(aggressive.savingsGoalAmount == 12000)
        #expect(aggressive.savingsGoalMonths == 6)
    }

    @Test func aGoalSaysWhatToPutAsideEachPeriod() {
        let preferences = SavingsPreferences(
            preset: .balanced, savingsGoalAmount: 20000, savingsGoalMonths: 6
        )
        // 20000 / 6 = 3333.333…, rounded to the cent.
        #expect(preferences.projectedPerPeriod() == Decimal(string: "3333.33"))
    }

    @Test func thereIsNoPerPeriodFigureWithoutBothHalvesOfAGoal() {
        #expect(SavingsPreferences(preset: .balanced, savingsGoalAmount: 20000).projectedPerPeriod() == nil)
        #expect(SavingsPreferences(preset: .balanced, savingsGoalMonths: 6).projectedPerPeriod() == nil)
        #expect(SavingsPreferences(
            preset: .balanced, savingsGoalAmount: 0, savingsGoalMonths: 6
        ).projectedPerPeriod() == nil)
    }

    @Test func percentagesThatMatchNoPresetAreCustom() {
        #expect(SavingsSplitPreset.matching(needsPct: 50, wantsPct: 30, savingsPct: 20) == .balanced)
        #expect(SavingsSplitPreset.matching(needsPct: 70, wantsPct: 20, savingsPct: 10) == .conservative)
        #expect(SavingsSplitPreset.matching(needsPct: 55, wantsPct: 25, savingsPct: 20) == .custom)
    }

    @Test func preferencesSurviveARoundTripThroughStorage() {
        let repository = UserDefaultsSavingsPreferencesRepository(
            defaults: UserDefaults(suiteName: UUID().uuidString)!
        )
        let preferences = SavingsPreferences(
            preset: .custom, needsPct: 55, wantsPct: 25, savingsPct: 20,
            savingsGoalAmount: Decimal(string: "1234.56"), savingsGoalMonths: 9
        )

        repository.setSavingsPreferences(preferences)

        #expect(repository.getSavingsPreferences() == preferences)
    }

    @Test func anEmptyStoreGivesTheDefault() {
        let repository = UserDefaultsSavingsPreferencesRepository(
            defaults: UserDefaults(suiteName: UUID().uuidString)!
        )
        #expect(repository.getSavingsPreferences() == .default)
    }
}
