//
//  SavingsPreferences.swift
//  minus
//

import Foundation

/// How the user wants their budget split, and what they're saving towards.
/// Drives the savings card on the analytics screen, which used to assume a
/// fixed 20% and a six-period horizon.
struct SavingsPreferences: Equatable {
    /// What the user actually picked. The percentages below are what gets
    /// shown: for a named preset they are the preset's own, and only `custom`
    /// lets the user move them.
    var preset: SavingsSplitPreset
    var needsPct: Int
    var wantsPct: Int
    var savingsPct: Int
    var savingsGoalAmount: Decimal?
    var savingsGoalMonths: Int?

    /// Above this share of the budget, spending has eaten into savings.
    var spendingCeilingPct: Int { needsPct + wantsPct }

    /// What to put aside each period to reach the goal in time. Nil when there
    /// is no goal, in which case the card falls back to its plain projection.
    func projectedPerPeriod() -> Decimal? {
        guard let goal = savingsGoalAmount, goal > 0,
              let months = savingsGoalMonths, months > 0
        else { return nil }

        var rounded = Decimal()
        var quotient = goal / Decimal(months)
        NSDecimalRound(&rounded, &quotient, 2, .plain)
        return rounded
    }

    static let `default` = SavingsPreferences(preset: .balanced)

    init(
        preset: SavingsSplitPreset,
        needsPct: Int? = nil,
        wantsPct: Int? = nil,
        savingsPct: Int? = nil,
        savingsGoalAmount: Decimal? = nil,
        savingsGoalMonths: Int? = nil
    ) {
        self.preset = preset
        self.needsPct = needsPct ?? preset.needsPct
        self.wantsPct = wantsPct ?? preset.wantsPct
        self.savingsPct = savingsPct ?? preset.savingsPct
        self.savingsGoalAmount = savingsGoalAmount
        self.savingsGoalMonths = savingsGoalMonths
    }

    /// Switching to a named preset takes its percentages; the goal is
    /// configured separately and survives the switch.
    func applying(_ preset: SavingsSplitPreset) -> SavingsPreferences {
        SavingsPreferences(
            preset: preset,
            needsPct: preset.needsPct,
            wantsPct: preset.wantsPct,
            savingsPct: preset.savingsPct,
            savingsGoalAmount: savingsGoalAmount,
            savingsGoalMonths: savingsGoalMonths
        )
    }
}

/// The one-tap splits, plus hand-tuning.
enum SavingsSplitPreset: String, CaseIterable {
    /// The classic 50/30/20, and the default.
    case balanced = "BALANCED"
    /// For someone with room to put more away.
    case aggressiveSaver = "AGGRESSIVE_SAVER"
    /// For a tight budget or a high cost of living.
    case conservative = "CONSERVATIVE"
    /// Whatever the user set with the sliders.
    case custom = "CUSTOM"

    var needsPct: Int {
        switch self {
        case .balanced: return 50
        case .aggressiveSaver: return 40
        case .conservative: return 70
        case .custom: return 50
        }
    }

    var wantsPct: Int {
        switch self {
        case .balanced: return 30
        case .aggressiveSaver: return 20
        case .conservative: return 20
        case .custom: return 30
        }
    }

    var savingsPct: Int {
        switch self {
        case .balanced: return 20
        case .aggressiveSaver: return 40
        case .conservative: return 10
        case .custom: return 20
        }
    }

    var displayName: String {
        switch self {
        case .balanced: return String(localized: "Balanced")
        case .aggressiveSaver: return String(localized: "Aggressive saver")
        case .conservative: return String(localized: "Conservative")
        case .custom: return String(localized: "Custom")
        }
    }

    /// Which preset a set of percentages corresponds to, for reading back
    /// values that were stored without one.
    static func matching(needsPct: Int, wantsPct: Int, savingsPct: Int) -> SavingsSplitPreset {
        allCases.first {
            $0 != .custom
                && $0.needsPct == needsPct
                && $0.wantsPct == wantsPct
                && $0.savingsPct == savingsPct
        } ?? .custom
    }
}
