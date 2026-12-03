//
//  SettingsViewModel.swift
//  minus
//

import Foundation

@MainActor
@Observable
class SettingsViewModel {
    var isExporting = false
    var exportedFileURL: URL?
    var errorMessage: String?

    var isImporting = false
    var importResultMessage: String?

    private let exportBackupUseCase: ExportBackupUseCase
    private let importBackupUseCase: ImportBackupUseCase
    private let splitModePreferenceRepository: SplitModePreferenceRepository
    private let creditCardPreferenceRepository: CreditCardPreferenceRepository
    private let savingsPreferencesRepository: SavingsPreferencesRepository
    private let syncGoalPocketUseCase: SyncGoalPocketUseCase

    /// Mirrored here so the form can bind to it; every change is written
    /// straight through.
    var savingsPreferences: SavingsPreferences

    init(
        periodRepo: PeriodRepository,
        transactionRepo: TransactionRepository,
        categoryRepo: CategoryRepository,
        savingsPocketRepo: SavingsPocketRepository,
        savingsPreferencesRepo: SavingsPreferencesRepository,
        recurrentOccurrenceRepo: RecurrentOccurrenceRepository,
        splitModePreferenceRepo: SplitModePreferenceRepository,
        creditCardPreferenceRepo: CreditCardPreferenceRepository
    ) {
        self.exportBackupUseCase = ExportBackupUseCase(
            periodRepository: periodRepo,
            transactionRepository: transactionRepo,
            savingsPocketRepository: savingsPocketRepo,
            recurrentOccurrenceRepository: recurrentOccurrenceRepo
        )
        self.importBackupUseCase = ImportBackupUseCase(
            periodRepository: periodRepo,
            transactionRepository: transactionRepo,
            categoryRepository: categoryRepo,
            savingsPocketRepository: savingsPocketRepo,
            recurrentOccurrenceRepository: recurrentOccurrenceRepo
        )
        self.splitModePreferenceRepository = splitModePreferenceRepo
        self.creditCardPreferenceRepository = creditCardPreferenceRepo
        self.savingsPreferencesRepository = savingsPreferencesRepo
        self.savingsPreferences = savingsPreferencesRepo.getSavingsPreferences()
        self.syncGoalPocketUseCase = SyncGoalPocketUseCase(
            pocketRepository: savingsPocketRepo, preferencesRepository: savingsPreferencesRepo
        )
    }

    /// Writes the preferences through and reconciles the goal pocket, so
    /// setting a goal here gives the analytics screen something to fill.
    func updateSavingsPreferences(_ updated: SavingsPreferences) {
        let previous = savingsPreferences
        savingsPreferences = updated
        savingsPreferencesRepository.setSavingsPreferences(updated)

        Task {
            do {
                try await syncGoalPocketUseCase.execute(previous: previous, updated: updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func exportCSV() async {
        isExporting = true
        errorMessage = nil
        do {
            let csv = try await exportBackupUseCase.execute(
                creditCardCutoffDay: creditCardPreferenceRepository.getCutoffDay()
            )
            exportedFileURL = try writeToTempFile(csv)
        } catch {
            errorMessage = error.localizedDescription
        }
        isExporting = false
    }

    func importCSV(from url: URL) async {
        isImporting = true
        errorMessage = nil
        importResultMessage = nil

        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        do {
            let csv = try String(contentsOf: url, encoding: .utf8)
            let result = try await importBackupUseCase.execute(csv: csv)

            if let cutoffDay = result.creditCardCutoffDay {
                creditCardPreferenceRepository.setCutoffDay(cutoffDay)
                creditCardPreferenceRepository.setCreditCardPaymentsEnabled(true)
            }

            importResultMessage = String(
                localized: "Imported \(result.importedTransactions) new and updated \(result.updatedTransactions) existing transactions across \(result.createdPeriods) new period(s)."
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isImporting = false
    }

    private func writeToTempFile(_ content: String) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let filename = "minus_backup-\(formatter.string(from: Date())).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
