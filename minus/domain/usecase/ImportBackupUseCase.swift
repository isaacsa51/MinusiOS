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
}

enum ImportBackupError: LocalizedError, Equatable {
    case emptyFile
    case missingHeader

    var errorDescription: String? {
        switch self {
        case .emptyFile:
            return String(localized: "The selected file is empty.")
        case .missingHeader:
            return String(localized: "The file doesn't look like a minus CSV backup.")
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

    func execute(csv: String) async throws -> ImportBackupResult {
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
        // Past periods, keyed by their external (Android) id. Each carries the
        // budget total and date range that nothing else in the file records.
        var archivedRows: [String: [String: String]] = [:]
        var transactionRows: [[String: String]] = []
        var pockets: [SavingsPocket] = []
        var occurrences: [RecurrentOccurrence] = []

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
                transactionRows.append(row)
            }
        }

        let creditCardCutoffDay = metaFields?["credit_card_cutoff_day"].flatMap { Int($0) }
        let dailyBudgetMode = Self.nonEmpty(metaFields?["split_mode"])
            .flatMap { DailyBudgetMode(rawValue: $0.uppercased()) }

        var periodIdCache: [String: UUID] = [:]
        var createdPeriods = 0

        if let metaFields, let currentExternalId = metaFields["current_period_id"], !currentExternalId.isEmpty {
            let localId = try await resolvedPeriodId(
                forExternalId: currentExternalId,
                fallback: { self.period(from: metaFields, externalId: currentExternalId) },
                createdCount: &createdPeriods
            )
            periodIdCache[currentExternalId] = localId
        }

        for (externalId, row) in archivedRows where periodIdCache[externalId] == nil {
            periodIdCache[externalId] = try await resolvedPeriodId(
                forExternalId: externalId,
                fallback: { self.period(from: row, externalId: externalId) },
                createdCount: &createdPeriods
            )
        }

        try await savingsPocketRepository.save(savingsPockets: pockets)
        try await recurrentOccurrenceRepository.save(recurrentOccurrences: occurrences)

        // One row per distinct name, the way Android's importer does it, so a
        // category's usage count reflects how many categories came in rather
        // than how many transactions mentioned them. Without this an imported
        // backup would leave the editor with no suggestions at all.
        var categoryIdsByName: [String: UUID] = [:]
        for name in Set(transactionRows.compactMap { Self.nonEmpty($0["category"]) ?? Self.nonEmpty($0["comment"]) }) {
            if let category = try await categoryRepository.findOrCreate(name: name) {
                categoryIdsByName[name] = category.id
            }
        }

        var importedCount = 0
        var updatedCount = 0

        for row in transactionRows {
            guard let dateString = row["date"], let createdAt = Self.dateTimeFormatter.date(from: dateString),
                  let amountString = row["amount"], let signedAmount = Decimal(string: amountString)
            else { continue }

            // Android writes income as a negative amount; this app stores a
            // magnitude plus `isIncome`.
            let isIncome = signedAmount < 0
            let amount = abs(signedAmount)
            let isAdjustment = row["is_adjustment"] == "1"
            let pocketExternalId = Self.nonEmpty(row["pocket_id"])
            // Android keeps a non-positive row only when it is an adjustment or
            // a pocket contribution. A signed amount always counts, so nothing
            // with money attached can be dropped here.
            guard amount > 0 || isAdjustment || pocketExternalId != nil else { continue }

            let externalPeriodId = (row["period_id"]?.isEmpty == false) ? row["period_id"]! : "0"
            let localPeriodId: UUID
            if let cached = periodIdCache[externalPeriodId] {
                localPeriodId = cached
            } else {
                localPeriodId = try await resolvedPeriodId(
                    forExternalId: externalPeriodId,
                    fallback: {
                        PeriodKey(
                            id: UUID(),
                            startDate: createdAt,
                            endDate: createdAt,
                            mappingNode: .activeBucket,
                            totalBudget: 0,
                            currency: Self.nonEmpty(metaFields?["currency_code"]) ?? "USD",
                            remainingStrategy: .SPLIT_EQUALLY,
                            periodType: .monthly,
                            daysInPeriod: 30,
                            externalId: externalPeriodId
                        )
                    },
                    createdCount: &createdPeriods
                )
                periodIdCache[externalPeriodId] = localPeriodId
            }

            let externalTransactionId = (row["id"]?.isEmpty == false) ? row["id"]! : UUID().uuidString
            // Android renamed this column to "category"; older iOS exports
            // still say "comment".
            let categoryName = Self.nonEmpty(row["category"]) ?? Self.nonEmpty(row["comment"])
            let extraNote = Self.nonEmpty(row["extra_note"])
            let isRecurrent = row["is_recurrent"] == "1"
            let frequency = isRecurrent ? row["frequency"].flatMap(RecurrentFrequency.init(rawValue:)) : nil
            let recurrentEndDate = row["end_date"].flatMap { $0.isEmpty ? nil : Self.dateFormatter.date(from: $0) } ?? nil
            let subscriptionDay = row["sub_day"].flatMap { Int($0) }
            let isCreditCardCharge = row["is_credit"] == "1"
            let isCreditCardPaid = row["is_credit_paid"] == "1"

            if let existing = try await transactionRepository.getTransaction(byClientGeneratedId: externalTransactionId) {
                let updated = Transaction(
                    id: existing.id,
                    amount: amount,
                    createdAt: createdAt,
                    clientGeneratedId: existing.clientGeneratedId,
                    periodId: localPeriodId,
                    recurrentFrequency: frequency,
                    recurrentEndDate: recurrentEndDate,
                    subscriptionDay: subscriptionDay,
                    categoryId: categoryName.flatMap { categoryIdsByName[$0] } ?? existing.categoryId,
                    categoryName: categoryName,
                    // The file now carries the sign, so it is the authority on
                    // whether this was income — not whatever is stored locally.
                    isIncome: isIncome,
                    isCreditCardCharge: isCreditCardCharge,
                    isCreditCardPaid: isCreditCardPaid,
                    extraNote: extraNote,
                    isAdjustment: isAdjustment,
                    pocketExternalId: pocketExternalId
                )
                try await transactionRepository.save(transaction: updated)
                updatedCount += 1
            } else {
                let created = Transaction(
                    id: UUID(),
                    amount: amount,
                    createdAt: createdAt,
                    clientGeneratedId: externalTransactionId,
                    periodId: localPeriodId,
                    recurrentFrequency: frequency,
                    recurrentEndDate: recurrentEndDate,
                    subscriptionDay: subscriptionDay,
                    // No category row means an uncategorized row, which has no
                    // category to point at — the id is then just a placeholder.
                    categoryId: categoryName.flatMap { categoryIdsByName[$0] } ?? UUID(),
                    categoryName: categoryName,
                    isIncome: isIncome,
                    isCreditCardCharge: isCreditCardCharge,
                    isCreditCardPaid: isCreditCardPaid,
                    extraNote: extraNote,
                    isAdjustment: isAdjustment,
                    pocketExternalId: pocketExternalId
                )
                try await transactionRepository.save(transaction: created)
                importedCount += 1
            }
        }

        return ImportBackupResult(
            importedTransactions: importedCount,
            updatedTransactions: updatedCount,
            createdPeriods: createdPeriods,
            creditCardCutoffDay: creditCardCutoffDay,
            dailyBudgetMode: dailyBudgetMode,
            importedSavingsPockets: pockets.count,
            importedRecurrentOccurrences: occurrences.count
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
    private func period(from fields: [String: String], externalId: String) -> PeriodKey {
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
            endDate: endDate,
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
