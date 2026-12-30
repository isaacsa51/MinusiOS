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
    var isImporting = false

    /// How the last export or import went, for the view to show in an alert.
    var notice: Notice?

    /// A file that has been read and summarized but not applied. Importing
    /// replaces the active budget, so nothing is written until the user has
    /// seen what they're trading.
    var pendingImport: PendingImport?

    /// The file the user said yes to, waiting for its sheet to close.
    private var approvedImport: PendingImport?

    struct Notice {
        let title: String
        let message: String
        /// The import left nothing running — either the file brought no budget
        /// and there wasn't one, or the one it brought had already ended.
        var needsBudgetSetup = false

        static func failure(_ error: Error) -> Notice {
            Notice(title: String(localized: "Error"), message: error.localizedDescription)
        }
    }

    struct PendingImport: Identifiable {
        let id = UUID()
        let csv: String
        let preview: ImportBackupPreview
    }

    private(set) var isLoadingDemo = false

    private let loadDemoPeriodUseCase: LoadDemoPeriodUseCase
    private let exportBackupUseCase: ExportBackupUseCase
    private let importBackupUseCase: ImportBackupUseCase
    private let splitModePreferenceRepository: SplitModePreferenceRepository
    private let creditCardPreferenceRepository: CreditCardPreferenceRepository

    init(
        periodRepo: PeriodRepository,
        transactionRepo: TransactionRepository,
        categoryRepo: CategoryRepository,
        savingsPocketRepo: SavingsPocketRepository,
        recurrentOccurrenceRepo: RecurrentOccurrenceRepository,
        splitModePreferenceRepo: SplitModePreferenceRepository,
        creditCardPreferenceRepo: CreditCardPreferenceRepository
    ) {
        self.loadDemoPeriodUseCase = LoadDemoPeriodUseCase(
            periodRepository: periodRepo,
            transactionRepository: transactionRepo,
            categoryRepository: categoryRepo,
            occurrenceRepository: recurrentOccurrenceRepo
        )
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
    }

    /// Replaces the running budget with the demo one. Returns whether it did.
    func loadDemo() async -> Bool {
        guard !isLoadingDemo else { return false }
        isLoadingDemo = true
        defer { isLoadingDemo = false }

        do {
            try await loadDemoPeriodUseCase.execute()
            return true
        } catch {
            notice = .failure(error)
            return false
        }
    }

    func exportCSV() async {
        isExporting = true
        do {
            let csv = try await exportBackupUseCase.execute(
                creditCardCutoffDay: creditCardPreferenceRepository.getCutoffDay()
            )
            exportedFileURL = try writeToTempFile(csv)
        } catch {
            notice = .failure(error)
        }
        isExporting = false
    }

    /// Reads the file and summarizes it. Writes nothing.
    func prepareImport(from url: URL) async {
        isImporting = true

        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        do {
            let csv = try String(contentsOf: url, encoding: .utf8)
            pendingImport = PendingImport(
                csv: csv, preview: try importBackupUseCase.preview(csv: csv)
            )
        } catch {
            notice = .failure(error)
        }
        isImporting = false
    }

    func cancelImport() {
        pendingImport = nil
    }

    /// Takes the file the user has just been shown, which closes its sheet.
    func approveImport() {
        approvedImport = pendingImport
        pendingImport = nil
    }

    /// Applies the approved file. Does nothing if the sheet was cancelled.
    func runApprovedImport() async {
        guard let pending = approvedImport else { return }
        approvedImport = nil
        isImporting = true

        do {
            let result = try await importBackupUseCase.execute(csv: pending.csv)

            if let cutoffDay = result.creditCardCutoffDay {
                creditCardPreferenceRepository.setCutoffDay(cutoffDay)
                creditCardPreferenceRepository.setCreditCardPaymentsEnabled(true)
            }

            notice = Notice(
                title: String(localized: "Import complete"),
                message: Self.summary(of: result),
                needsBudgetSetup: result.activePeriod == .needsSetup
            )
        } catch {
            notice = .failure(error)
        }
        isImporting = false
    }

    /// Says what happened to the live budget as well as the counts: replacing
    /// it is the part of an import the user most needs to notice.
    private static func summary(of result: ImportBackupResult) -> String {
        let counts = String(
            localized: "Imported \(result.importedTransactions) new and updated \(result.updatedTransactions) existing transactions across \(result.createdPeriods) new period(s)."
        )

        switch result.activePeriod {
        case .replacedFromFile:
            return counts + " " + String(localized: "The backup's budget is now the one in use.")
        case .keptExisting:
            return counts + " " + String(localized: "Your current budget was left as it is.")
        case .needsSetup:
            return counts + " " + String(localized: "There's no budget running — set one up to carry on.")
        }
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
