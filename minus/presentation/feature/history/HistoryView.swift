//
//  HistoryView.swift
//  minus
//
//  Rendered inside TopSheetContainer from EditorView.
//

import SwiftUI

struct HistoryView: View {
    var activePeriod: PeriodKey?
    var onEditTransaction: ((Transaction) -> Void)?

    @Environment(\.dependencies) private var dependencies
    @State private var viewModel: HistoryViewModel?

    @AppStorage("showPastPeriodExpenses") private var showPastPeriodExpensesEnabled = true
    @AppStorage("invertHistoryOrder") private var invertHistoryOrder = false
    @State private var expandedRowId: String?
    @State private var showPastPeriods = false
    @State private var showPlannedInPeriod = true
    @State private var collapsedDates: Set<String> = []
    @State private var didCollapseMonthDays = false
    @State private var isShowingFilters = false

    private var activePeriodId: UUID? { activePeriod?.id }

    /// An open budget has no period to scope to, so the history shows every
    /// month instead of "this period" and everything before it.
    private var isOpenPeriod: Bool { activePeriod?.periodType == .open }

    private var currencySymbol: String {
        Currency.find(byCode: activePeriod?.currency ?? "")?.symbol ?? "$"
    }

    private var transactions: [Transaction] {
        viewModel?.transactions ?? []
    }

    private var currentPeriodTransactions: [Transaction] {
        guard let periodId = activePeriodId else { return transactions }
        return transactions.filter { $0.periodId == periodId }
    }

    private var recurringInPeriod: [Transaction] {
        // An open budget spans everything, so a charge started under an
        // earlier budget still belongs here — unless nothing is left to charge.
        if isOpenPeriod {
            return transactions.filter {
                $0.recurrentFrequency != nil && viewModel?.nextChargeDates[$0.id] != nil
            }
        }
        return currentPeriodTransactions.filter { $0.recurrentFrequency != nil }
    }

    private var recurringOutsidePeriod: [Transaction] {
        guard let periodId = activePeriodId else { return [] }
        return transactions.filter { $0.periodId != periodId && $0.recurrentFrequency != nil }
    }

    private var pastPeriodTransactions: [Transaction] {
        guard let periodId = activePeriodId else { return [] }
        return transactions.filter { $0.periodId != periodId }
    }

    private func groupTransactions(_ source: [Transaction]) -> [(date: String, transactions: [Transaction], total: Decimal)] {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMMM"

        let grouped = Dictionary(grouping: source) { tx in
            calendar.startOfDay(for: tx.createdAt)
        }

        return grouped
            // Oldest first when inverted — days and the rows inside them, so
            // the whole list reads one way rather than two.
            .sorted { invertHistoryOrder ? $0.key < $1.key : $0.key > $1.key }
            .map { (date, txs) in
                let sorted = txs.sorted {
                    invertHistoryOrder ? $0.createdAt < $1.createdAt : $0.createdAt > $1.createdAt
                }
                let total = sorted.reduce(Decimal.zero) { total, tx in
                    tx.isIncome ? total - tx.amount : total + tx.amount
                }
                return (date: formatter.string(from: date), transactions: sorted, total: total)
            }
    }

    /// One calendar month of history: what came in, what went out, and the
    /// days themselves. Months with no movement never appear, because nothing
    /// groups into them.
    private struct MonthGroup: Identifiable {
        var id: Date { month }
        let month: Date
        let title: String
        let income: Decimal
        let expenses: Decimal
        let days: [(date: String, transactions: [Transaction], total: Decimal)]

        /// What the month left behind, which is the figure that stands in for
        /// available money while the budget is open.
        var net: Decimal { income - expenses }
    }

    private func monthGroups(of source: [Transaction]) -> [MonthGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: source) { tx in
            calendar.date(from: calendar.dateComponents([.year, .month], from: tx.createdAt))
                ?? calendar.startOfDay(for: tx.createdAt)
        }

        return grouped
            .sorted { invertHistoryOrder ? $0.key < $1.key : $0.key > $1.key }
            .map { month, txs in
                MonthGroup(
                    month: month,
                    title: Self.monthFormatter.string(from: month),
                    income: txs.filter(\.isIncome).reduce(Decimal.zero) { $0 + $1.amount },
                    expenses: txs.filter { !$0.isIncome }.reduce(Decimal.zero) { $0 + $1.amount },
                    days: groupTransactions(txs)
                )
            }
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMM")
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    private static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .full
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            searchBar

        ScrollView {
            if transactions.isEmpty {
                Text("No transactions yet")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.minus.textSecondary)
                    .padding(.top, 40)
            } else {
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    if viewModel?.isFiltering == true {
                        searchResults
                    } else if isOpenPeriod {
                        plannedSection
                        monthSections(for: transactions)
                    } else {
                        periodSections
                    }
                }
            }
        }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $isShowingFilters) {
            if let viewModel {
                HistoryFilterSheet(viewModel: viewModel)
            }
        }
        .task {
            guard viewModel == nil else { return }
            let vm = HistoryViewModel(
                transactionRepository: dependencies.transactionRepository,
                periodRepository: dependencies.periodRepository,
                categoryRepository: dependencies.categoryRepository,
                occurrenceRepository: dependencies.recurrentOccurrenceRepository
            )
            viewModel = vm
            await vm.load()
            if isOpenPeriod, !didCollapseMonthDays {
                didCollapseMonthDays = true
                collapsedDates = Set(monthGroups(of: transactions).flatMap { $0.days.map(\.date) })
            }
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel?.errorMessage != nil },
            set: { if !$0 { viewModel?.errorMessage = nil } }
        )) {
            Button("OK") { viewModel?.errorMessage = nil }
        } message: {
            Text(viewModel?.errorMessage ?? "")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.minus.textSecondary)

                TextField(
                    "Search",
                    text: Binding(
                        get: { viewModel?.searchText ?? "" },
                        set: { viewModel?.searchText = $0 }
                    )
                )
                .font(.system(size: 15))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)

                if viewModel?.searchText.isEmpty == false {
                    Button {
                        viewModel?.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.minus.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.minus.surface)
            .clipShape(Capsule())

            Button {
                isShowingFilters = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 20))
                        .foregroundStyle(
                            (viewModel?.activeFilter.activeFilterCount ?? 0) > 0
                                ? Color.minus.primaryAction
                                : Color.minus.textSecondary
                        )

                    // A count rather than a dot: three filters on and one on
                    // look the same otherwise, and that is when people forget
                    // why the list looks short.
                    if let count = viewModel?.activeFilter.activeFilterCount, count > 0 {
                        Text("\(count)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 14, height: 14)
                            .background(Color.minus.primaryAction)
                            .clipShape(Circle())
                            .offset(x: 5, y: -4)
                    }
                }
                .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Filters")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    /// A flat list of what matched, newest first. The period sections don't
    /// apply to a search: "recurring outside period" has no meaning once the
    /// list is a set of matches.
    @ViewBuilder
    private var searchResults: some View {
        let matches = viewModel?.matchingTransactions ?? []

        if matches.isEmpty {
            VStack(spacing: 8) {
                Text("Nothing matches")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.minus.textPrimary)
                Button("Clear search and filters") { viewModel?.clearFilters() }
                    .font(.system(size: 14))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 50)
        } else {
            HStack {
                Text(matches.count == 1
                     ? String(localized: "1 match")
                     : String(localized: "\(matches.count) matches"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.minus.textSecondary)
                Spacer()
                Text(formatAmount(matches.reduce(Decimal.zero) { total, tx in
                    tx.isIncome ? total - tx.amount : total + tx.amount
                }))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.minus.textPrimary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)

            transactionSections(for: groupTransactions(matches), sectionId: "search")
        }
    }

    /// The default layout: this period, then everything before it.
    @ViewBuilder
    private var periodSections: some View {
        plannedSection

        monthSections(for: currentPeriodTransactions)

        if !recurringOutsidePeriod.isEmpty {
            RecurringSectionHeader(title: "Planned transactions outside this period")
            recurringList(for: recurringOutsidePeriod, sectionId: "recurringOutsidePeriod")
        }

        if showPastPeriodExpensesEnabled && !pastPeriodTransactions.isEmpty {
            PastPeriodDivider(isExpanded: showPastPeriods) {
                withAnimation(.easeInOut(duration: 0.3)) {
                    showPastPeriods.toggle()
                }
            }

            if showPastPeriods {
                transactionSections(for: groupTransactions(pastPeriodTransactions), sectionId: "past")
            }
        }
    }

    /// Recurring and one-off scheduled transactions, kept apart from the
    /// day-by-day list and hideable.
    @ViewBuilder
    private var plannedSection: some View {
        if !recurringInPeriod.isEmpty {
            PlannedToggleHeader(isExpanded: showPlannedInPeriod, count: recurringInPeriod.count) {
                withAnimation(.easeInOut(duration: 0.25)) { showPlannedInPeriod.toggle() }
            }

            if showPlannedInPeriod {
                recurringList(for: recurringInPeriod, sectionId: "recurringInPeriod")
            }
        }
    }

    /// Calendar months, each with what came in, what went out and what it left
    /// behind, followed by its days.
    @ViewBuilder
    private func monthSections(for source: [Transaction]) -> some View {
        ForEach(monthGroups(of: source)) { month in
            MonthDivider(title: month.title)

            HStack(spacing: 10) {
                summaryPill(text: incomeText(month.income), color: Color.minus.incomePill)
                summaryPill(text: expenseText(month.expenses), color: Color.minus.expensePill)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            summaryPill(text: netText(month.net), color: Color.minus.netPill)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

            transactionSections(
                for: month.days,
                sectionId: "month-\(month.id.timeIntervalSince1970)",
                showsTotalInHeader: true
            )
        }
    }

    private func summaryPill(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 26, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - Monthly figures

    private func incomeText(_ value: Decimal) -> String {
        value > 0 ? "+" + absoluteAmount(value) : absoluteAmount(0)
    }

    private func expenseText(_ value: Decimal) -> String {
        value > 0 ? "\u{2212}" + absoluteAmount(value) : absoluteAmount(0)
    }

    private func netText(_ value: Decimal) -> String {
        if value > 0 { return "+" + absoluteAmount(value) }
        if value < 0 { return "\u{2212}" + absoluteAmount(-value) }
        return absoluteAmount(0)
    }

    private func absoluteAmount(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        let magnitude = value < 0 ? -value : value
        let formatted = formatter.string(from: magnitude as NSDecimalNumber) ?? "0"
        return "\(currencySymbol)\(formatted)"
    }

    /// A day's running total is positive when it was spending, so a day that
    /// ended up ahead is the one that gets a sign.
    private func dayTotalText(_ total: Decimal) -> String {
        total < 0 ? "+" + absoluteAmount(-total) : absoluteAmount(total)
    }

    @ViewBuilder
    private func transactionSections(
        for groups: [(date: String, transactions: [Transaction], total: Decimal)],
        sectionId: String,
        showsTotalInHeader: Bool = false
    ) -> some View {
        ForEach(groups, id: \.date) { group in
            let isCollapsed = collapsedDates.contains(group.date)

            Section {
                if !isCollapsed {
                    VStack(spacing: 0) {
                        ForEach(group.transactions) { tx in
                            let rowId = "\(sectionId)-\(tx.id)"
                            TransactionRow(
                                categoryName: tx.categoryName ?? (tx.isIncome ? String(localized: "Income") : String(localized: "Expense")),
                                time: Self.timeFormatter.string(from: tx.createdAt),
                                amount: formatAmount(tx.amount, isIncome: tx.isIncome),
                                isIncome: tx.isIncome,
                                isExpanded: expandedRowId == rowId,
                                fullDate: Self.fullDateFormatter.string(from: tx.createdAt),
                                extraNote: tx.extraNote,
                                onTap: {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        if expandedRowId == rowId {
                                            expandedRowId = nil
                                        } else {
                                            expandedRowId = rowId
                                        }
                                    }
                                },
                                onEdit: {
                                    onEditTransaction?(tx)
                                },
                                onDelete: {
                                    deleteTransaction(id: tx.id)
                                },
                                nextChargeDate: viewModel?.nextChargeDates[tx.id],
                                recurrenceEndDate: tx.recurrentEndDate,
                                isRecurrent: tx.recurrentFrequency != nil,
                                onMarkAsPaid: markAsPaidAction(for: tx)
                            )

                            if tx.id != group.transactions.last?.id {
                                Divider()
                                    .padding(.leading, 16)
                            }
                        }
                    }
                    .background(Color.minus.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 16)

                    if !showsTotalInHeader {
                        HStack {
                            Spacer()
                            Text("Total: \(formatAmount(group.total))")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.minus.textSecondary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 12)
                    } else {
                        Spacer().frame(height: 12)
                    }
                }
            } header: {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        if isCollapsed {
                            collapsedDates.remove(group.date)
                        } else {
                            collapsedDates.insert(group.date)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.minus.textSecondary)
                            .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        Text(group.date)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.minus.textSecondary)
                        Spacer()

                        if showsTotalInHeader {
                            Text(dayTotalText(group.total))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.minus.textSecondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(Color.minus.background)
            }
        }
    }

    @ViewBuilder
    private func recurringList(for items: [Transaction], sectionId: String) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { tx in
                let rowId = "\(sectionId)-\(tx.id)"
                TransactionRow(
                    categoryName: tx.categoryName ?? (tx.isIncome ? String(localized: "Income") : String(localized: "Expense")),
                    time: Self.timeFormatter.string(from: tx.createdAt),
                    amount: formatAmount(tx.amount, isIncome: tx.isIncome),
                    isIncome: tx.isIncome,
                    isExpanded: expandedRowId == rowId,
                    fullDate: Self.fullDateFormatter.string(from: tx.createdAt),
                    extraNote: tx.extraNote,
                    onTap: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            if expandedRowId == rowId {
                                expandedRowId = nil
                            } else {
                                expandedRowId = rowId
                            }
                        }
                    },
                    onEdit: {
                        onEditTransaction?(tx)
                    },
                    onDelete: {
                        deleteTransaction(id: tx.id)
                    },
                    nextChargeDate: viewModel?.nextChargeDates[tx.id],
                    recurrenceEndDate: tx.recurrentEndDate,
                    isRecurrent: tx.recurrentFrequency != nil,
                    onMarkAsPaid: markAsPaidAction(for: tx)
                )

                if tx.id != items.last?.id {
                    Divider()
                        .padding(.leading, 16)
                }
            }
        }
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private func formatAmount(_ value: Decimal, isIncome: Bool = false) -> String {
        let amount = absoluteAmount(value)
        return isIncome ? "+\(amount)" : amount
    }

    /// Only a recurring charge with something still outstanding can be
    /// settled; everything else gets no button at all.
    private func markAsPaidAction(for transaction: Transaction) -> (() -> Void)? {
        guard transaction.recurrentFrequency != nil,
              viewModel?.nextChargeDates[transaction.id] != nil
        else { return nil }

        return {
            withAnimation(.easeInOut(duration: 0.25)) { expandedRowId = nil }
            Task { await viewModel?.markAsPaid(transaction) }
        }
    }

    private func deleteTransaction(id: UUID) {
        withAnimation(.easeInOut(duration: 0.25)) {
            expandedRowId = nil
        }
        Task {
            await viewModel?.deleteTransaction(id: id)
        }
    }
}

private struct TransactionRow: View {
    /// What a recurring charge's state reads as.
    ///
    /// A charge past its end date has no occurrence left, which is why no
    /// button appears for it — so it says so outright instead of leaving the
    /// row looking broken.
    static func recurrenceStatus(nextChargeDate: Date?, endDate: Date?) -> String {
        let calendar = Calendar.current

        guard let nextChargeDate else {
            guard let endDate else { return String(localized: "No charges left") }
            return String(localized: "Ended \(Self.shortDateFormatter.string(from: endDate))")
        }

        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: Date()),
            to: calendar.startOfDay(for: nextChargeDate)
        ).day ?? 0

        switch days {
        case ..<0: return String(localized: "Overdue")
        case 0: return String(localized: "Today")
        case 1: return String(localized: "Tomorrow")
        default:
            return String(
                localized: "\(Self.shortDateFormatter.string(from: nextChargeDate)) · in \(days) days"
            )
        }
    }

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return f
    }()

    let categoryName: String
    let time: String
    let amount: String
    let isIncome: Bool
    let isExpanded: Bool
    let fullDate: String
    let extraNote: String?
    let onTap: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    /// Only set for a recurring charge with an occurrence still outstanding.
    var nextChargeDate: Date? = nil
    /// Set for any recurring charge, so a finished one can say so rather than
    /// just showing no button.
    var recurrenceEndDate: Date? = nil
    var isRecurrent: Bool = false
    var onMarkAsPaid: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTap) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(categoryName)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.minus.textPrimary)
                        Text(time)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.minus.textSecondary)
                    }
                    Spacer()
                    Text(amount)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isIncome ? Color.minus.success : Color.minus.textPrimary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.minus.textSecondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 0) {
                    Divider()
                        .padding(.leading, 16)

                    VStack(spacing: 8) {
                        DetailInfoRow(label: "Date", value: fullDate)
                        DetailInfoRow(label: "Category", value: categoryName)
                        DetailInfoRow(label: "Amount", value: amount)

                        if let extraNote, !extraNote.isEmpty {
                            DetailInfoRow(label: "Note", value: extraNote)
                        }

                        if isRecurrent {
                            DetailInfoRow(
                                label: "Next charge",
                                value: Self.recurrenceStatus(
                                    nextChargeDate: nextChargeDate,
                                    endDate: recurrenceEndDate
                                )
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    HStack(spacing: 12) {
                        Button(action: onEdit) {
                            Label("Edit", systemImage: "pencil")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color.minus.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.minus.surfaceSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button(action: onDelete) {
                            Label("Delete", systemImage: "trash")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color.minus.destructive)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.minus.destructive.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, onMarkAsPaid == nil ? 10 : 0)

                    if let onMarkAsPaid, nextChargeDate != nil {
                        Button(action: onMarkAsPaid) {
                            Label("Mark as paid", systemImage: "checkmark.circle")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.minus.primaryAction)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

private struct DetailInfoRow: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Color.minus.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.minus.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// The month's name between two hand-drawn rules, which is how the history
/// separates one month from the next.
private struct MonthDivider: View {
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            squiggle
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.minus.textSecondary)
                .fixedSize()
            squiggle
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background(Color.minus.background)
    }

    private var squiggle: some View {
        Squiggle()
            .stroke(
                Color.minus.textSecondary.opacity(0.45),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
            )
            .frame(height: 8)
    }
}

private struct Squiggle: Shape {
    var wavelength: CGFloat = 16
    var amplitude: CGFloat = 2.5

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        path.move(to: CGPoint(x: rect.minX, y: midY))

        var x = rect.minX
        while x < rect.maxX {
            let next = Swift.min(x + wavelength, rect.maxX)
            path.addCurve(
                to: CGPoint(x: next, y: midY),
                control1: CGPoint(x: x + wavelength / 4, y: midY - amplitude),
                control2: CGPoint(x: x + wavelength * 3 / 4, y: midY + amplitude)
            )
            x = next
        }
        return path
    }
}

private struct RecurringSectionHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "repeat")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.minus.primaryAction)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.minus.primaryAction)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct PlannedToggleHeader: View {
    let isExpanded: Bool
    let count: Int
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 0 : -90))
                Text(isExpanded
                     ? "Hide planned transactions in this period"
                     : "Show planned transactions in this period")
                    .font(.system(size: 14, weight: .semibold))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text("\(count)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.minus.textSecondary)
            }
            .foregroundStyle(Color.minus.primaryAction)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct PastPeriodDivider: View {
    let isExpanded: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                line
                HStack(spacing: 6) {
                    Text(isExpanded ? "Hide past periods" : "View past periods")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.minus.textSecondary)
                }
                .layoutPriority(1)
                line
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .buttonStyle(.plain)
    }

    private var line: some View {
        Rectangle()
            .fill(Color.minus.divider)
            .frame(height: 1)
    }
}

private class PreviewTransactionRepository: TransactionRepository {
    let currentPeriodId: UUID
    let pastPeriodId: UUID

    init(currentPeriodId: UUID, pastPeriodId: UUID) {
        self.currentPeriodId = currentPeriodId
        self.pastPeriodId = pastPeriodId
    }

    func save(transaction: Transaction) async throws {}
    func delete(transactionId: UUID) async throws {}
    func getTransaction(id: UUID) async throws -> Transaction? { nil }
    func getTransaction(byClientGeneratedId clientGeneratedId: String) async throws -> Transaction? { nil }
    func getTransactions(forPeriod periodId: UUID) async throws -> [Transaction] { [] }
    func getTransactions(forCategory categoryId: UUID) async throws -> [Transaction] { [] }
    func getTransactions(between startDate: Date, and endDate: Date) async throws -> [Transaction] { [] }

    func getAllTransactions() async throws -> [Transaction] {
        let calendar = Calendar.current
        let now = Date()

        let currentTransactions: [(Double, String, Date)] = [
            (45.50, "Lunch", now),
            (12.00, "Coffee", now),
            (230.00, "Groceries", calendar.date(byAdding: .day, value: -1, to: now)!),
            (89.99, "Gas", calendar.date(byAdding: .day, value: -1, to: now)!),
            (15.00, "Snacks", calendar.date(byAdding: .day, value: -2, to: now)!),
        ]

        let pastTransactions: [(Double, String, Date)] = [
            (500.00, "Rent", calendar.date(byAdding: .day, value: -35, to: now)!),
            (120.00, "Electric Bill", calendar.date(byAdding: .day, value: -36, to: now)!),
            (65.00, "Internet", calendar.date(byAdding: .day, value: -36, to: now)!),
        ]

        let current = currentTransactions.map { amount, category, date in
            Transaction(
                id: UUID(), amount: Decimal(amount), createdAt: date,
                clientGeneratedId: UUID().uuidString, periodId: currentPeriodId,
                categoryId: UUID(), categoryName: category
            )
        }
        let past = pastTransactions.map { amount, category, date in
            Transaction(
                id: UUID(), amount: Decimal(amount), createdAt: date,
                clientGeneratedId: UUID().uuidString, periodId: pastPeriodId,
                categoryId: UUID(), categoryName: category
            )
        }
        return current + past
    }
}

#Preview("By period") {
    let currentPeriodId = UUID()
    let pastPeriodId = UUID()

    return TopSheetContainer(isPresented: .constant(true)) {
        HistoryView(activePeriod: previewPeriod(id: currentPeriodId, type: .monthly))
    }
    .environment(\.dependencies, .preview(transactionRepository: PreviewTransactionRepository(currentPeriodId: currentPeriodId, pastPeriodId: pastPeriodId)))
}

#Preview("Open budget") {
    let currentPeriodId = UUID()
    let pastPeriodId = UUID()

    return TopSheetContainer(isPresented: .constant(true)) {
        HistoryView(activePeriod: previewPeriod(id: currentPeriodId, type: .open))
    }
    .environment(\.dependencies, .preview(transactionRepository: PreviewTransactionRepository(currentPeriodId: currentPeriodId, pastPeriodId: pastPeriodId)))
}

private func previewPeriod(id: UUID, type: BudgetPeriod) -> PeriodKey {
    PeriodKey(
        id: id,
        startDate: Calendar.current.date(byAdding: .month, value: -2, to: Date()) ?? Date(),
        endDate: type == .open ? nil : Date(),
        mappingNode: .activeBucket,
        totalBudget: 15000,
        currency: "EUR",
        remainingStrategy: .SPLIT_EQUALLY,
        periodType: type,
        daysInPeriod: 30
    )
}
