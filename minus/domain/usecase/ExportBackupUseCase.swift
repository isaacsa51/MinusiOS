//
//  ExportBackupUseCase.swift
//  minus
//

import Foundation

class ExportBackupUseCase {
    private let periodRepository: PeriodRepository
    private let transactionRepository: TransactionRepository
    private let savingsPocketRepository: SavingsPocketRepository
    private let recurrentOccurrenceRepository: RecurrentOccurrenceRepository

    init(
        periodRepository: PeriodRepository,
        transactionRepository: TransactionRepository,
        savingsPocketRepository: SavingsPocketRepository,
        recurrentOccurrenceRepository: RecurrentOccurrenceRepository
    ) {
        self.periodRepository = periodRepository
        self.transactionRepository = transactionRepository
        self.savingsPocketRepository = savingsPocketRepository
        self.recurrentOccurrenceRepository = recurrentOccurrenceRepository
    }

    func execute(creditCardCutoffDay: Int? = nil) async throws -> String {
        let activePeriod = try await periodRepository.getActivePeriod()
        let allPeriods = try await periodRepository.getAllPeriods()
        let transactions = try await transactionRepository.getAllTransactions()
        let pockets = try await savingsPocketRepository.getSavingsPockets()
        let occurrences = try await recurrentOccurrenceRepository.getRecurrentOccurrences()

        let periodIdentities: [UUID: String] = Dictionary(
            uniqueKeysWithValues: allPeriods.map { ($0.id, $0.externalId ?? $0.id.uuidString) }
        )
        let spentByPeriod = Dictionary(grouping: transactions, by: \.periodId)
            .mapValues { txs in
                txs.reduce(Decimal.zero) { $0 + ($1.isIncome ? -$1.amount : $1.amount) }
            }

        // Row order mirrors the Android exporter: metadata, pockets, archived
        // periods, resolved occurrences, then the transactions.
        var lines: [String] = [Self.header]
        if let activePeriod {
            lines.append(metaRow(for: activePeriod, creditCardCutoffDay: creditCardCutoffDay))
        }
        lines.append(contentsOf: pockets.map(pocketRow))
        // Past periods, newest first — without these a round trip would lose
        // every budget the user has closed out, since nothing else in the file
        // records a period's total or date range.
        lines.append(contentsOf: allPeriods
            .filter { $0.id != activePeriod?.id }
            .map { archivedRow(for: $0, spent: spentByPeriod[$0.id] ?? 0, periodIdentities: periodIdentities) }
        )
        lines.append(contentsOf: occurrences.map(occurrenceRow))
        lines.append(contentsOf: transactions.map { row(for: $0, periodIdentities: periodIdentities) })

        return lines.joined(separator: "\r\n")
    }

    /// Column order is a contract shared with the Android app — don't reorder,
    /// and only ever append.
    private static let columns = [
        "date", "amount", "category", "extra_note", "is_recurrent", "frequency", "end_date", "sub_day",
        "id", "is_credit", "is_credit_paid", "period_id", "created_at",
        "budget_total", "budget_period", "budget_start_date", "budget_end_date",
        "currency_code", "days_in_period", "rollover_enabled", "rollover_carry_forward",
        "remaining_budget_strategy", "current_period_started_at_millis", "current_period_id",
        "credit_card_cutoff_day", "split_mode", "is_adjustment", "pocket_id"
    ]

    private static let header = columns.joined(separator: ",")

    /// Writes the named fields into their columns and leaves the rest blank,
    /// so a row never has to count its own padding.
    private func row(_ values: [String: String]) -> String {
        Self.columns
            .map { csvField(values[$0] ?? "") }
            .joined(separator: ",")
    }

    private func row(for transaction: Transaction, periodIdentities: [UUID: String]) -> String {
        // Income is a negative amount on the wire, the way Android stores it;
        // `isIncome` plus a positive magnitude is this app's own shape.
        let signedAmount = transaction.isIncome ? -transaction.amount : transaction.amount

        return row([
            "date": Self.dateTimeFormatter.string(from: transaction.createdAt),
            "amount": amountString(signedAmount),
            "category": transaction.categoryName ?? "",
            "extra_note": transaction.extraNote ?? "",
            "is_recurrent": flag(transaction.isRecurrent),
            "frequency": transaction.recurrentFrequency?.rawValue ?? "",
            "end_date": transaction.recurrentEndDate.map(Self.dateFormatter.string(from:)) ?? "",
            "sub_day": transaction.subscriptionDay.map(String.init) ?? "",
            "id": transaction.clientGeneratedId,
            "is_credit": flag(transaction.isCreditCardCharge),
            "is_credit_paid": flag(transaction.isCreditCardPaid),
            "period_id": periodIdentities[transaction.periodId] ?? transaction.periodId.uuidString,
            "created_at": String(millis(transaction.createdAt)),
            "is_adjustment": flag(transaction.isAdjustment),
            "pocket_id": transaction.pocketExternalId ?? ""
        ])
    }

    private func archivedRow(
        for period: PeriodKey,
        spent: Decimal,
        periodIdentities: [UUID: String]
    ) -> String {
        row([
            "date": "__ARCHIVED__",
            "amount": amountString(spent, minimumFractionDigits: 2),
            "period_id": periodIdentities[period.id] ?? period.id.uuidString,
            "created_at": String(millis(period.effectiveEndDate)),
            "budget_total": amountString(period.totalBudget, minimumFractionDigits: 2),
            "budget_period": period.periodType.rawValue.uppercased(),
            "budget_start_date": Self.dateFormatter.string(from: period.startDate),
            "budget_end_date": Self.dateFormatter.string(from: period.effectiveEndDate),
            "currency_code": period.currency
        ])
    }

    private func metaRow(for period: PeriodKey, creditCardCutoffDay: Int?) -> String {
        let hasCarryOver = flag(period.carryOverAmount > 0)

        return row([
            "date": "__META__",
            "budget_total": amountString(period.totalBudget, minimumFractionDigits: 2),
            "budget_period": period.periodType.rawValue.uppercased(),
            "budget_start_date": Self.dateFormatter.string(from: period.startDate),
            // An open period writes only a real end date, never its rolled
            // horizon: Android does the same, so that importing one doesn't
            // freeze a budget that is supposed to keep running.
            "budget_end_date": period.periodType == .open
                ? period.endDate.map(Self.dateFormatter.string(from:)) ?? ""
                : Self.dateFormatter.string(from: period.effectiveEndDate),
            "currency_code": period.currency,
            "days_in_period": String(period.daysInPeriod),
            "rollover_enabled": hasCarryOver,
            "rollover_carry_forward": hasCarryOver,
            "remaining_budget_strategy": period.remainingStrategy.rawValue,
            "current_period_started_at_millis": String(millis(period.startDate)),
            "current_period_id": period.externalId ?? period.id.uuidString,
            "credit_card_cutoff_day": creditCardCutoffDay.map(String.init) ?? "",
            "split_mode": period.dailyMode.rawValue
        ])
    }

    /// Savings pockets come from the Android app and nothing here reads them;
    /// they are written back so the file keeps them.
    private func pocketRow(for pocket: SavingsPocket) -> String {
        row([
            "date": "__POCKET__",
            "id": pocket.id,
            "category": pocket.name,
            "amount": pocket.target.map { amountString($0) } ?? "",
            "end_date": pocket.targetDate.map(Self.dateFormatter.string(from:)) ?? "",
            "created_at": String(millis(pocket.createdAt))
        ])
    }

    /// A recurring charge the user already marked paid or skipped. Android
    /// reads these back to stop counting it against the budget.
    private func occurrenceRow(for occurrence: RecurrentOccurrence) -> String {
        row([
            "date": "__PAID_OCCURRENCE__",
            "id": occurrence.transactionExternalId,
            "budget_period": occurrence.status.rawValue,
            "budget_start_date": Self.dateFormatter.string(from: occurrence.occurrenceDate)
        ])
    }

    private func flag(_ value: Bool) -> String {
        value ? "1" : "0"
    }

    private func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    private func amountString(_ amount: Decimal, minimumFractionDigits: Int = 0) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = minimumFractionDigits
        formatter.maximumFractionDigits = 2
        formatter.decimalSeparator = "."
        return formatter.string(from: amount as NSDecimalNumber) ?? "0"
    }

    private func csvField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") else {
            return value
        }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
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
