//
//  AppDependencies.swift
//  minus
//

import Foundation
import SwiftData

struct AppDependencies {
    let transactionRepository: any TransactionRepository
    let periodRepository: any PeriodRepository
    let categoryRepository: any CategoryRepository
    let savingsPocketRepository: any SavingsPocketRepository
    let savingsPreferencesRepository: any SavingsPreferencesRepository
    let recurrentOccurrenceRepository: any RecurrentOccurrenceRepository
    let splitModePreferenceRepository: any SplitModePreferenceRepository
    let creditCardPreferenceRepository: any CreditCardPreferenceRepository
    let reservedChargesPreferenceRepository: any ReservedChargesPreferenceRepository
}

extension AppDependencies {
    static func preview(
        transactionRepository: (any TransactionRepository)? = nil,
        periodRepository: (any PeriodRepository)? = nil
    ) -> AppDependencies {
        let container = ModelContainerProvider.makeInMemoryContainer()
        return AppDependencies(
            transactionRepository: transactionRepository ?? TransactionRepositoryImpl(context: container.mainContext),
            periodRepository: periodRepository ?? PeriodReportRepositoryImpl(context: container.mainContext),
            categoryRepository: CategoryRepositoryImpl(context: container.mainContext),
            savingsPocketRepository: SavingsPocketRepositoryImpl(context: container.mainContext),
            savingsPreferencesRepository: UserDefaultsSavingsPreferencesRepository(),
            recurrentOccurrenceRepository: RecurrentOccurrenceRepositoryImpl(context: container.mainContext),
            splitModePreferenceRepository: UserDefaultsSplitModePreferenceRepository(),
            creditCardPreferenceRepository: UserDefaultsCreditCardPreferenceRepository(),
            reservedChargesPreferenceRepository: UserDefaultsReservedChargesPreferenceRepository()
        )
    }
}
