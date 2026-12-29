//
//  UpdateBudgetPeriodUseCase.swift
//  minus
//

import Foundation

/// Rewrites a period in place. Unlike `CreateBudgetPeriodUseCase`, nothing is
/// closed and nothing is carried over: `settings.totalBudget` is the whole
/// budget, and the period keeps its id, so its transactions stay attached.
class UpdateBudgetPeriodUseCase {
    private let repository: PeriodRepository

    init(repository: PeriodRepository) {
        self.repository = repository
    }

    func execute(period: PeriodKey, settings: BudgetSettings) async throws -> PeriodKey {
        let updated = PeriodKey(
            id: period.id,
            startDate: settings.startDate,
            endDate: settings.period == .open ? nil : PeriodKey.endOfDay(settings.getPeriodEndDate()),
            mappingNode: period.mappingNode,
            totalBudget: settings.totalBudget,
            currency: settings.currency,
            remainingStrategy: settings.remainingBudgetStrategy,
            periodType: settings.period,
            daysInPeriod: settings.getDaysForPeriod(),
            // The day-one lump is part of the total, so it can't exceed it.
            carryOverAmount: min(period.carryOverAmount, settings.totalBudget),
            externalId: period.externalId,
            dailyMode: settings.dailyBudgetMode,
            surplusDecisions: period.surplusDecisions
        )

        try await repository.save(period: updated)

        PeriodEndNotificationService.cancel(periodId: updated.id)
        if let endDate = updated.endDate {
            PeriodEndNotificationService.schedule(periodId: updated.id, endDate: endDate)
        }

        return updated
    }
}
