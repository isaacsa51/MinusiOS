//
//  PeriodReportRepositoryImpl.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 09/05/26.
//

import Foundation
import SwiftData

class PeriodReportRepositoryImpl: PeriodRepository {
    private let context: ModelContext
    
    init(context: ModelContext) {
        self.context = context
    }

    func save(period: PeriodKey) async throws {
        let entity = PeriodEntity(
            id: period.id,
            startDate: period.startDate,
            endDate: period.endDate,
            mappingMode: period.mappingNode.rawValue,
            totalBudget: NSDecimalNumber(decimal: period.totalBudget).doubleValue,
            currency: period.currency,
            remainingStrategy: period.remainingStrategy.rawValue,
            periodType: period.periodType.rawValue,
            daysInPeriod: period.daysInPeriod,
            carryOverAmount: NSDecimalNumber(decimal: period.carryOverAmount).doubleValue,
            externalId: period.externalId,
            dailyMode: period.dailyMode.rawValue,
            surplusDecisions: PeriodKey.encodeSurplusDecisions(period.surplusDecisions)
        )

        context.insert(entity)
        try context.save()
        await refreshWidgets()
    }

    func getPeriod(id: UUID) async throws -> PeriodKey? {
        let predicate = #Predicate<PeriodEntity> { $0.id == id }
        var descriptor = FetchDescriptor<PeriodEntity>(predicate: predicate)
        descriptor.fetchLimit = 1

        if let entity = try context.fetch(descriptor).first {
            return mapToDomain(entity)
        }
        return nil
    }

    func getPeriod(byExternalId externalId: String) async throws -> PeriodKey? {
        let predicate = #Predicate<PeriodEntity> { $0.externalId == externalId }
        var descriptor = FetchDescriptor<PeriodEntity>(predicate: predicate)
        descriptor.fetchLimit = 1

        if let entity = try context.fetch(descriptor).first {
            return mapToDomain(entity)
        }
        return nil
    }
    
    func getActivePeriod() async throws -> PeriodKey? {
        let descriptor = FetchDescriptor<PeriodEntity>(
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let entities = try context.fetch(descriptor)
        let now = Date()

        if let entity = entities.first(where: { $0.endDate == nil || $0.endDate! > now }) {
            return mapToDomain(entity)
        }
        return nil
    }
    
    func getAllPeriods() async throws -> [PeriodKey] {
        let descriptor = FetchDescriptor<PeriodEntity>(
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        
        let entities = try context.fetch(descriptor)
        return entities.map { mapToDomain($0) }
    }
    
    func closePeriod(id: UUID, finalEndDate: Date) async throws {
        let predicate = #Predicate<PeriodEntity> { $0.id == id }
        var descriptor = FetchDescriptor<PeriodEntity>(predicate: predicate)
        descriptor.fetchLimit = 1
        
        if let entity = try context.fetch(descriptor).first {
            entity.endDate = finalEndDate
            try context.save()
            await refreshWidgets()
        }
    }

    func deletePeriod(id: UUID) async throws {
        let predicate = #Predicate<PeriodEntity> { $0.id == id }
        for entity in try context.fetch(FetchDescriptor<PeriodEntity>(predicate: predicate)) {
            context.delete(entity)
        }
        try context.save()
        await refreshWidgets()
    }

    // Reads the expenses rather than assuming none: a period is also saved when
    // it is edited, and by then the heatmap has days to show.
    private func refreshWidgets() async {
        let active = try? await getActivePeriod()
        BudgetOverviewSnapshotWriter.refresh(activePeriod: active)

        var expenses: [Transaction] = []
        if let active {
            expenses = (try? await TransactionRepositoryImpl(context: context)
                .getTransactions(forPeriod: active.id)) ?? []
        }
        SpendingHeatmapSnapshotWriter.refresh(period: active, expenses: expenses)
    }

    private func mapToDomain(_ entity: PeriodEntity) -> PeriodKey {
        return PeriodKey(
            id: entity.id,
            startDate: entity.startDate,
            endDate: entity.endDate,
            mappingNode: PeriodMappingNode(rawValue: entity.mappingMode) ?? .activeBucket,
            totalBudget: Decimal(entity.totalBudget),
            currency: entity.currency,
            remainingStrategy: RemainingBudgetStrategy(rawValue: entity.remainingStrategy) ?? .ASK_ALWAYS,
            periodType: BudgetPeriod(rawValue: entity.periodType) ?? .monthly,
            daysInPeriod: entity.daysInPeriod,
            carryOverAmount: Decimal(entity.carryOverAmount),
            externalId: entity.externalId,
            // Periods created before daily modes existed behaved as DYNAMIC.
            dailyMode: entity.dailyMode.flatMap(DailyBudgetMode.init(rawValue:)) ?? .DYNAMIC,
            surplusDecisions: PeriodKey.decodeSurplusDecisions(entity.surplusDecisions)
        )
    }
}
