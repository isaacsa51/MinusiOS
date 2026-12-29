//
//  ImportBackupUseCase.swift
//  minus
//

import Foundation

struct ImportBackupResult {
    let importedTransactions: Int
    let updatedTransactions: Int
    let createdPeriods: Int
    let creditCardCutoffDay: Int?
    /// From the `split_mode` column. Despite the name this is the daily budget
    /// mode, not the pill window — the pill window is a local preference that
    /// never travels in the backup.
    let dailyBudgetMode: DailyBudgetMode?
    /// Android-only records this app stores but doesn't read yet, kept so a
    /// later export doesn't drop them.
    let importedSavingsPockets: Int
    let importedRecurrentOccurrences: Int
    let activePeriod: ImportedActivePeriod
}

/// What the import did about which budget is the live one.
enum ImportedActivePeriod: Equatable {
    /// The file carried a budget, so it took over and whatever was running
    /// was closed out.
    case replacedFromFile
    /// The file carried none, so the budget already in use stays.
    case keptExisting
    /// Neither the file nor the app has one, so the user has to set one up.
    case needsSetup
}

/// What a backup file holds, read without writing any of it.
struct ImportBackupPreview: Equatable {
    /// Transactions landing in the file's own current period, recurring
    /// templates excluded — the figure that answers "how much is in here".
    let currentPeriodTransactions: Int
    let totalTransactions: Int
    let recurringPayments: Int
    let completedPeriods: Int
    let savingsPockets: Int
    let resolvedOccurrences: Int
    let budgetTotal: Decimal?
    let currencyCode: String
    let periodStart: Date?
    let periodEnd: Date?
    /// Rows the file carries that can't be read, and will be left out.
    let discardedRows: Int
    /// The file carries a budget of its own, which will take over from the
    /// active one.
    let replacesActiveBudget: Bool

    /// A file that would replace the active budget *and* has rows it can't
    /// read is not worth the trade: the user would lose what they have for an
    /// incomplete copy. Android refuses the same case.
    var isBlocked: Bool { replacesActiveBudget && discardedRows > 0 }

    var isEmpty: Bool {
        totalTransactions == 0 && completedPeriods == 0 && !replacesActiveBudget
    }
}

enum ImportBackupError: LocalizedError, Equatable {
    case emptyFile
    case missingHeader

    var errorDescription: String? {
        switch self {
        case .emptyFile:
            return String(localized: "The selected file is empty.")
        case .missingHeader:
            return String(localized: "The file doesn't look like a Minus CSV backup.")
        }
    }
}

class ImportBackupUseCase {
    private let periodRepository: PeriodRepository
    private let transactionRepository: TransactionRepository
    private let categoryRepository: CategoryRepository
    private let savingsPocketRepository: SavingsPocketRepository
    private let recurrentOccurrenceRepository: RecurrentOccurrenceRepository

    init(
        periodRepository: PeriodRepository,
        transactionRepository: TransactionRepository,
        categoryRepository: CategoryRepository,
        savingsPocketRepository: SavingsPocketRepository,
        recurrentOccurrenceRepository: RecurrentOccurrenceRepository
    ) {
        self.periodRepository = periodRepository
        self.transactionRepository = transactionRepository
        self.categoryRepository = categoryRepository
        self.savingsPocketRepository = savingsPocketRepository
        self.recurrentOccurrenceRepository = recurrentOccurrenceRepository
    }

    /// Reads the file and reports what it holds, without writing anything.
    /// Importing replaces the active budget, so the user gets to see what
    /// they're trading before it happens.
    func preview(csv: String) throws -> ImportBackupPreview {
        let parsed = try parse(csv: csv)
        let currentPeriodId = Self.nonEmpty(parsed.metaFields?["current_period_id"])
        let oneOffs = parsed.rows.filter { !$0.isRecurrent }

        return ImportBackupPreview(
            currentPeriodTransactions: currentPeriodId
                .map { id in oneOffs.filter { $0.externalPeriodId == id }.count }
                ?? oneOffs.count,
            totalTransactions: parsed.rows.count,
            recurringPayments: parsed.rows.filter(\.isRecurrent).count,
            completedPeriods: parsed.archivedRows.count,
            savingsPockets: parsed.pockets.count,
            resolvedOccurrences: parsed.occurrences.count,
            budgetTotal: Self.nonEmpty(parsed.metaFields?["budget_total"])
                .flatMap { Decimal(string: $0) },
            currencyCode: Self.nonEmpty(parsed.metaFields?["currency_code"]) ?? "USD",
            periodStart: Self.nonEmpty(parsed.metaFields?["budget_start_date"])
                .flatMap { Self.dateFormatter.date(from: $0) },
            periodEnd: Self.nonEmpty(parsed.metaFields?["budget_end_date"])
                .flatMap { Self.dateFormatter.date(from: $0) },
            discardedRows: parsed.discardedRows,
            replacesActiveBudget: parsed.metaFields != nil
        )
    }

    func execute(csv: String) async throws -> ImportBackupResult {
        let parsed = try parse(csv: csv)
        let metaFields = parsed.metaFields

        let creditCardCutoffDay = metaFields?["credit_card_cutoff_day"].flatMap { Int($0) }
        let dailyBudgetMode = Self.nonEmpty(metaFields?["split_mode"])
            .flatMap { DailyBudgetMode(rawValue: $0.uppercased()) }

        var periodIdCache: [String: UUID] = [:]
        var createdPeriods = 0

        // Captured before anything is written, so "what was running" means
        // what the user had, not what the file just created.
        let previouslyActive = try await periodRepository.getActivePeriod()
        var importedActivePeriodId: UUID?

        if let metaFields, let currentExternalId = metaFields["current_period_id"], !currentExternalId.isEmpty {
            let localId = try await resolvedPeriodId(
                forExternalId: currentExternalId,
                fallback: { self.period(from: metaFields, externalId: currentExternalId, isRunning: true) },
                createdCount: &createdPeriods
            )
            periodIdCache[currentExternalId] = localId
            importedActivePeriodId = localId
        }

        for (externalId, row) in parsed.archivedRows where periodIdCache[externalId] == nil {
            periodIdCache[externalId] = try await resolvedPeriodId(
                forExternalId: externalId,
                fallback: { self.period(from: row, externalId: externalId) },
                createdCount: &createdPeriods
            )
        }

        // The file's budget takes over. Without this the old one stays live:
        // `getActivePeriod` picks the latest start date that hasn't ended, and
        // a budget created today outranks one the file says began weeks ago.
        let activePeriodOutcome = try await adoptActivePeriod(
            importedId: importedActivePeriodId, previouslyActive: previouslyActive
        )

        try await savingsPocketRepository.save(savingsPockets: parsed.pockets)
        try await recurrentOccurrenceRepository.save(recurrentOccurrences: parsed.occurrences)

        // One row per distinct name, the way Android's importer does it, so a
        // category's usage count reflects how many categories came in rather
        // than how many transactions mentioned them. Without this an imported
        // backup would leave the editor with no suggestions at all.
        var categoryIdsByName: [String: UUID] = [:]
        for name in Set(parsed.rows.compactMap(\.categoryName)) {
            if let category = try await categoryRepository.findOrCreate(name: name) {
                categoryIdsByName[name] = category.id
            }
        }

        var importedCount = 0
        var updatedCount = 0

        for row in parsed.rows {
            let localPeriodId: UUID
            if let cached = periodIdCache[row.externalPeriodId] {
                localPeriodId = cached
            } else {
                localPeriodId = try await resolvedPeriodId(
                    forExternalId: row.externalPeriodId,
                    fallback: {
                        PeriodKey(
                            id: UUID(),
                            startDate: row.createdAt,
                            endDate: row.createdAt,
                            mappingNode: .activeBucket,
                            totalBudget: 0,
                            currency: Self.nonEmpty(metaFields?["currency_code"]) ?? "USD",
                            remainingStrategy: .SPLIT_EQUALLY,
                            periodType: .monthly,
                            daysInPeriod: 30,
                            externalId: row.externalPeriodId
                        )
                    },
                    createdCount: &createdPeriods
                )
                periodIdCache[row.externalPeriodId] = localPeriodId
            }

            let resolvedCategoryId = row.categoryName.flatMap { categoryIdsByName[$0] }

            if let existing = try await transactionRepository
                .getTransaction(byClientGeneratedId: row.externalTransactionId) {
                try await transactionRepository.save(transaction: Transaction(
                    id: existing.id,
                    amount: row.amount,
                    createdAt: row.createdAt,
                    clientGeneratedId: existing.clientGeneratedId,
                    periodId: localPeriodId,
                    recurrentFrequency: row.frequency,
                    recurrentEndDate: row.recurrentEndDate,
                    subscriptionDay: row.subscriptionDay,
                    categoryId: resolvedCategoryId ?? existing.categoryId,
                    categoryName: row.categoryName,
                    // The file carries the sign, so it is the authority on
                    // whether this was income — not whatever is stored locally.
                    isIncome: row.isIncome,
                    isCreditCardCharge: row.isCreditCardCharge,
                    isCreditCardPaid: row.isCreditCardPaid,
                    extraNote: row.extraNote,
                    isAdjustment: row.isAdjustment,
                    pocketExternalId: row.pocketExternalId
                ))
                updatedCount += 1
            } else {
                try await transactionRepository.save(transaction: Transaction(
                    id: UUID(),
                    amount: row.amount,
                    createdAt: row.createdAt,
                    clientGeneratedId: row.externalTransactionId,
                    periodId: localPeriodId,
                    recurrentFrequency: row.frequency,
                    recurrentEndDate: row.recurrentEndDate,
                    subscriptionDay: row.subscriptionDay,
                    // No category row means an uncategorized row, which has no
                    // category to point at — the id is then a placeholder.
                    categoryId: resolvedCategoryId ?? UUID(),
                    categoryName: row.categoryName,
                    isIncome: row.isIncome,
                    isCreditCardCharge: row.isCreditCardCharge,
                    isCreditCardPaid: row.isCreditCardPaid,
                    extraNote: row.extraNote,
                    isAdjustment: row.isAdjustment,
                    pocketExternalId: row.pocketExternalId
                ))
                importedCount += 1
            }
        }

        return ImportBackupResult(
            importedTransactions: importedCount,
            updatedTransactions: updatedCount,
            createdPeriods: createdPeriods,
            creditCardCutoffDay: creditCardCutoffDay,
            dailyBudgetMode: dailyBudgetMode,
            importedSavingsPockets: parsed.pockets.count,
            importedRecurrentOccurrences: parsed.occurrences.count,
            activePeriod: activePeriodOutcome
        )
    }

    /// Makes the file's budget the live one by closing everything else that is
    /// still open. Closing rather than deleting: the old budget keeps its
    /// transactions and becomes a past period.
    private func adoptActivePeriod(
        importedId: UUID?,
        previouslyActive: PeriodKey?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> ImportedActivePeriod {
        guard let importedId else {
            // The file brought no budget of its own, so nothing changes hands.
            return previouslyActive == nil ? .needsSetup : .keptExisting
        }

        let imported = try await periodRepository.getPeriod(id: importedId)

        for period in try await periodRepository.getAllPeriods() {
            guard period.id != importedId else { continue }
            // Already closed periods are the file's own history.
            guard period.endDate == nil || period.endDate! > now else { continue }

            // End it the day before the imported budget starts, so the two
            // don't overlap — but never before it began, and never in the
            // future, which would leave it open.
            let dayBefore = imported.map {
                calendar.date(
                    byAdding: .day, value: -1, to: calendar.startOfDay(for: $0.startDate)
                ) ?? now
            } ?? now
            let finalEnd = Swift.min(Swift.max(dayBefore, period.startDate), now)

            try await periodRepository.closePeriod(id: period.id, finalEndDate: finalEnd)
        }

        // An old backup can carry a budget that has already ended. Closing the
        // user's own then leaves nothing running, and they need to be told
        // rather than left with no budget and no prompt.
        return try await periodRepository.getActivePeriod() == nil
            ? .needsSetup
            : .replacedFromFile
    }

    // MARK: - Reading the file

    /// A row that survived validation, decoded once so the write pass doesn't
    /// have to read the strings again.
    private struct ParsedTransactionRow {
        let createdAt: Date
        let amount: Decimal
        let isIncome: Bool
        let isAdjustment: Bool
        let pocketExternalId: String?
        let externalPeriodId: String
        let externalTransactionId: String
        let categoryName: String?
        let extraNote: String?
        let frequency: RecurrentFrequency?
        let recurrentEndDate: Date?
        let subscriptionDay: Int?
        let isCreditCardCharge: Bool
        let isCreditCardPaid: Bool

        /// What will actually be stored as recurring — a declared frequency
        /// this app doesn't know comes in as a plain expense.
        var isRecurrent: Bool { frequency != nil }
    }

    private struct ParsedBackup {
        let metaFields: [String: String]?
        /// Past periods, keyed by their external (Android) id. Each carries
        /// the budget total and date range nothing else in the file records.
        let archivedRows: [String: [String: String]]
        let pockets: [SavingsPocket]
        let occurrences: [RecurrentOccurrence]
        let rows: [ParsedTransactionRow]
        /// Transaction rows the file carries that can't be read.
        let discardedRows: Int
    }

    /// Reads and validates, and writes nothing — which is what lets the same
    /// pass serve both the preview and the import.
    private func parse(csv: String) throws -> ParsedBackup {
        var lines = csv
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)

        guard !lines.isEmpty else { throw ImportBackupError.emptyFile }

        let header = parseCSVLine(lines.removeFirst())
        guard header.contains("date"), header.contains("amount") else {
            throw ImportBackupError.missingHeader
        }
        let columnIndex = Dictionary(uniqueKeysWithValues: header.enumerated().map { ($1, $0) })

        var metaFields: [String: String]?
        var archivedRows: [String: [String: String]] = [:]
        var pockets: [SavingsPocket] = []
        var occurrences: [RecurrentOccurrence] = []
        var rows: [ParsedTransactionRow] = []
        var discarded = 0

        for line in lines {
            let fields = parseCSVLine(line)
            var row: [String: String] = [:]
            for (name, index) in columnIndex where index < fields.count {
                row[name] = fields[index]
            }

            switch row["date"] {
            case "__META__":
                metaFields = row
            case "__ARCHIVED__":
                if let externalId = Self.nonEmpty(row["period_id"]) {
                    archivedRows[externalId] = row
                }
            case "__POCKET__":
                if let pocket = Self.pocket(from: row) {
                    pockets.append(pocket)
                }
            case "__PAID_OCCURRENCE__":
                if let occurrence = Self.recurrentOccurrence(from: row) {
                    occurrences.append(occurrence)
                }
            default:
                if let parsed = Self.transactionRow(from: row) {
                    rows.append(parsed)
                } else {
                    discarded += 1
                }
            }
        }

        return ParsedBackup(
            metaFields: metaFields,
            archivedRows: archivedRows,
            pockets: pockets,
            occurrences: occurrences,
            rows: rows,
            discardedRows: discarded
        )
    }

    /// Nil for a row that can't be read as a transaction, which the preview
    /// counts as discarded.
    private static func transactionRow(from row: [String: String]) -> ParsedTransactionRow? {
        guard let dateString = row["date"], let createdAt = dateTimeFormatter.date(from: dateString),
              let amountString = row["amount"], let signedAmount = Decimal(string: amountString)
        else { return nil }

        // Android writes income as a negative amount; this app stores a
        // magnitude plus `isIncome`.
        let isAdjustment = row["is_adjustment"] == "1"
        let pocketExternalId = nonEmpty(row["pocket_id"])
        let amount = abs(signedAmount)

        // Android keeps a non-positive row only when it is an adjustment or a
        // pocket contribution. A signed amount always counts, so nothing with
        // money attached can be dropped here.
        guard amount > 0 || isAdjustment || pocketExternalId != nil else { return nil }

        let isRecurrent = row["is_recurrent"] == "1"

        return ParsedTransactionRow(
            createdAt: createdAt,
            amount: amount,
            isIncome: signedAmount < 0,
            isAdjustment: isAdjustment,
            pocketExternalId: pocketExternalId,
            externalPeriodId: nonEmpty(row["period_id"]) ?? "0",
            externalTransactionId: nonEmpty(row["id"]) ?? UUID().uuidString,
            // Android renamed this column to "category"; older iOS exports
            // still say "comment".
            categoryName: nonEmpty(row["category"]) ?? nonEmpty(row["comment"]),
            extraNote: nonEmpty(row["extra_note"]),
            frequency: isRecurrent ? row["frequency"].flatMap(RecurrentFrequency.init(rawValue:)) : nil,
            recurrentEndDate: nonEmpty(row["end_date"]).flatMap { dateFormatter.date(from: $0) },
            subscriptionDay: row["sub_day"].flatMap { Int($0) },
            isCreditCardCharge: row["is_credit"] == "1",
            isCreditCardPaid: row["is_credit_paid"] == "1"
        )
    }

    private func resolvedPeriodId(
        forExternalId externalId: String,
        fallback: () throws -> PeriodKey,
        createdCount: inout Int
    ) async throws -> UUID {
        if let existing = try await periodRepository.getPeriod(byExternalId: externalId) {
            return existing.id
        }
        let newPeriod = try fallback()
        try await periodRepository.save(period: newPeriod)
        createdCount += 1
        return newPeriod.id
    }

    /// Builds a period from either a `__META__` row (the active period) or an
    /// `__ARCHIVED__` one (a closed period). Archived rows carry fewer columns,
    /// so the gaps fall back to what the date range implies.
    ///
    /// The file only has the end's date, so a running period gets that whole
    /// day; an archived one must not, or it could come back to life today.
    private func period(
        from fields: [String: String], externalId: String, isRunning: Bool = false
    ) -> PeriodKey {
        let totalBudget = Self.nonEmpty(fields["budget_total"]).flatMap { Decimal(string: $0) } ?? 0
        let periodType = Self.nonEmpty(fields["budget_period"])
            .flatMap { BudgetPeriod(rawValue: $0.lowercased()) } ?? .monthly
        let startDate = Self.nonEmpty(fields["budget_start_date"])
            .flatMap { Self.dateFormatter.date(from: $0) } ?? Date()
        let endDate = Self.nonEmpty(fields["budget_end_date"])
            .flatMap { Self.dateFormatter.date(from: $0) }
        let currency = Self.nonEmpty(fields["currency_code"]) ?? "USD"
        let strategy = Self.nonEmpty(fields["remaining_budget_strategy"])
            .flatMap { RemainingBudgetStrategy(rawValue: $0) } ?? .SPLIT_EQUALLY
        // Archived rows carry no split_mode, so closed periods land on DYNAMIC.
        let dailyMode = Self.nonEmpty(fields["split_mode"])
            .flatMap { DailyBudgetMode(rawValue: $0.uppercased()) } ?? .DYNAMIC
        let daysInPeriod = Self.nonEmpty(fields["days_in_period"]).flatMap { Int($0) }
            ?? endDate.map { Self.inclusiveDayCount(from: startDate, to: $0) }
            ?? 30

        return PeriodKey(
            id: UUID(),
            startDate: startDate,
            endDate: isRunning ? endDate.map { PeriodKey.endOfDay($0) } : endDate,
            mappingNode: .activeBucket,
            totalBudget: totalBudget,
            currency: currency,
            remainingStrategy: strategy,
            periodType: periodType,
            daysInPeriod: daysInPeriod,
            externalId: externalId,
            dailyMode: dailyMode
        )
    }

    /// A `__POCKET__` row. Nothing in this app reads pockets; they are parsed
    /// so that a later export can write them back unchanged.
    private static func pocket(from fields: [String: String]) -> SavingsPocket? {
        guard let id = nonEmpty(fields["id"]) else { return nil }

        return SavingsPocket(
            id: id,
            // Android's goal pocket has no name, so a blank one is meaningful.
            name: fields["category"] ?? "",
            target: nonEmpty(fields["amount"]).flatMap { Decimal(string: $0) },
            targetDate: nonEmpty(fields["end_date"]).flatMap { dateFormatter.date(from: $0) },
            createdAt: nonEmpty(fields["created_at"])
                .flatMap { Int64($0) }
                .map { Date(timeIntervalSince1970: Double($0) / 1000) } ?? Date()
        )
    }

    /// A `__PAID_OCCURRENCE__` row: one occurrence of a recurring charge the
    /// user already paid or skipped. `id` is the recurring transaction's id and
    /// `budget_period` doubles as the status column.
    private static func recurrentOccurrence(from fields: [String: String]) -> RecurrentOccurrence? {
        guard let transactionId = nonEmpty(fields["id"]),
              let occurrenceDate = nonEmpty(fields["budget_start_date"])
                  .flatMap({ dateFormatter.date(from: $0) })
        else { return nil }

        return RecurrentOccurrence(
            transactionExternalId: transactionId,
            occurrenceDate: occurrenceDate,
            status: nonEmpty(fields["budget_period"])
                .flatMap { RecurrentOccurrenceStatus(rawValue: $0.uppercased()) } ?? .PAID
        )
    }

    /// A present-but-blank CSV field means "absent", not "empty string".
    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func inclusiveDayCount(from start: Date, to end: Date) -> Int {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: start),
            to: calendar.startOfDay(for: end)
        ).day ?? 0
        return max(1, days + 1)
    }

    private func parseCSVLine(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let char = chars[i]
            if inQuotes {
                if char == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        current.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    current.append(char)
                }
            } else if char == "\"" {
                inQuotes = true
            } else if char == "," {
                fields.append(current)
                current = ""
            } else {
                current.append(char)
            }
            i += 1
        }
        fields.append(current)
        return fields
    }

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}
