//
//  GetCurrentPeriodIdIUseCase.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 09/05/26.
//

import Foundation

class GetCurrentPeriodIdIUseCase {
    private let repository: PeriodRepository
    
    init(repository: PeriodRepository) {
        self.repository = repository
    }
    
    func execute() async throws -> PeriodKey? {
        guard let period = try await repository.getActivePeriod() else { return nil }

        // Periods saved before the end covered the whole final day still stop
        // partway through it. Only a running one is touched: a closed period's
        // end is the moment it was closed.
        guard period.periodType != .open, let endDate = period.endDate else { return period }
        let endOfDay = PeriodKey.endOfDay(endDate)
        guard endDate < endOfDay else { return period }

        try await repository.closePeriod(id: period.id, finalEndDate: endOfDay)
        PeriodEndNotificationService.schedule(periodId: period.id, endDate: endOfDay)
        return try await repository.getActivePeriod()
    }
}
