//
//  SettingsView.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 10/05/26.
//

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dependencies) private var dependencies
    @Environment(NavigationRouter.self) private var router
    @AppStorage("showPastPeriodExpenses") private var showPastPeriodExpenses = true
    @AppStorage("useCreditCardPayments") private var useCreditCardPayments = false
    @AppStorage("creditCardCutoffDay") private var creditCardCutoffDay = 0
    @AppStorage("useTransactionNotes") private var useTransactionNotes = false
    @State private var viewModel: SettingsViewModel?
    @State private var goalAmountText = ""
    @State private var isShowingWidgetGallery = false
    @State private var showCutoffPrompt = false
    @State private var cutoffDayInput = ""
    @State private var showFileImporter = false
    @State private var reserveUpcomingCharges = false

    var body: some View {
        List {
            Section {
                NavigationLink(value: Destinations.appearance) {
                    HStack(spacing: 12) {
                        Image(systemName: "paintpalette")
                            .foregroundStyle(Color.minus.primaryAction)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Appearance")
                            Text(themeManager.selectedScheme.displayName)
                                .font(.footnote)
                                .foregroundStyle(Color.minus.textSecondary)
                        }
                    }
                }
            }

            Section("History") {
                Toggle("Show past period expenses", isOn: $showPastPeriodExpenses)
                    .tint(Color.minus.primaryAction)

                Text("Shows or hides past budget periods' expenses in the history.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Credit Card") {
                Toggle("Use credit card payments", isOn: $useCreditCardPayments)
                    .tint(Color.minus.primaryAction)

                if useCreditCardPayments {
                    Button {
                        cutoffDayInput = creditCardCutoffDay > 0 ? String(creditCardCutoffDay) : ""
                        showCutoffPrompt = true
                    } label: {
                        HStack {
                            Text("Cutoff day")
                                .foregroundStyle(Color.minus.textPrimary)
                            Spacer()
                            Text(creditCardCutoffDay > 0 ? "\(creditCardCutoffDay)" : "Not set")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Text("Mark your expenses as credit card charges from the numpad and track them by cutoff day.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Notes") {
                Toggle("Add notes to transactions", isOn: $useTransactionNotes)
                    .tint(Color.minus.primaryAction)

                Text("Adds an optional note field under the category, so you can record what an expense was actually for. Notes you've already written stay visible in the history if you turn this off.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Budget") {
                Toggle("Reserve upcoming charges", isOn: Binding(
                    get: { reserveUpcomingCharges },
                    set: { newValue in
                        reserveUpcomingCharges = newValue
                        dependencies.reservedChargesPreferenceRepository
                            .setReserveUpcomingChargesEnabled(newValue)
                    }
                ))
                .tint(Color.minus.primaryAction)

                Text("Sets aside every recurring charge due later in the current period from day one, instead of deducting each one on its due date. Your remaining budget and daily amount will only show what is truly free to spend.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Savings") {
                if let viewModel {
                    Picker("Split", selection: Binding(
                        get: { viewModel.savingsPreferences.preset },
                        set: { viewModel.updateSavingsPreferences(viewModel.savingsPreferences.applying($0)) }
                    )) {
                        ForEach(SavingsSplitPreset.allCases, id: \.self) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }

                    Text("\(viewModel.savingsPreferences.needsPct)% needs · \(viewModel.savingsPreferences.wantsPct)% wants · \(viewModel.savingsPreferences.savingsPct)% savings")
                        .font(.footnote)
                        .foregroundStyle(Color.minus.textSecondary)

                    if viewModel.savingsPreferences.preset == .custom {
                        Stepper(
                            "Savings \(viewModel.savingsPreferences.savingsPct)%",
                            value: Binding(
                                get: { viewModel.savingsPreferences.savingsPct },
                                set: { newValue in
                                    var updated = viewModel.savingsPreferences
                                    updated.savingsPct = newValue
                                    // Needs and wants share whatever is left,
                                    // so the three always add up to a budget.
                                    let remaining = 100 - newValue
                                    updated.needsPct = (remaining * 5) / 8
                                    updated.wantsPct = remaining - updated.needsPct
                                    viewModel.updateSavingsPreferences(updated)
                                }
                            ),
                            in: 0...100,
                            step: 5
                        )
                    }

                    HStack {
                        Text("Goal")
                        Spacer()
                        TextField("None", text: Binding(
                            get: { goalAmountText },
                            set: { goalAmountText = $0 }
                        ))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 140)
                        .onSubmit { commitGoalAmount(viewModel) }
                    }

                    Stepper(
                        viewModel.savingsPreferences.savingsGoalMonths.map {
                            $0 == 1
                                ? String(localized: "Over 1 period")
                                : String(localized: "Over \($0) periods")
                        } ?? String(localized: "No horizon set"),
                        value: Binding(
                            get: { viewModel.savingsPreferences.savingsGoalMonths ?? 6 },
                            set: { newValue in
                                var updated = viewModel.savingsPreferences
                                updated.savingsGoalMonths = newValue
                                viewModel.updateSavingsPreferences(updated)
                            }
                        ),
                        in: 1...60
                    )
                }

                Text("Sets the share of your budget the analytics screen measures you against. A goal also creates a savings pocket to put money into.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Data") {
                Button {
                    Task { await viewModel?.exportCSV() }
                } label: {
                    HStack {
                        Label("Export CSV backup", systemImage: "square.and.arrow.up")
                        if viewModel?.isExporting == true {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(viewModel == nil || viewModel?.isExporting == true)

                Button {
                    showFileImporter = true
                } label: {
                    HStack {
                        Label("Import CSV backup", systemImage: "square.and.arrow.down")
                        if viewModel?.isImporting == true {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(viewModel == nil || viewModel?.isImporting == true)

                if let errorMessage = viewModel?.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if let importResultMessage = viewModel?.importResultMessage {
                    Text(importResultMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                NavigationLink("How CSV backups work", value: Destinations.csvGuide)

                Text("Export or import your transactions, recurring payments, and budget period data in CSV format, compatible with the Android app.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("More") {
                Button {
                    isShowingWidgetGallery = true
                } label: {
                    Label("Widgets", systemImage: "square.grid.2x2")
                }

                NavigationLink(value: Destinations.featureLab) {
                    Label("Feature lab", systemImage: "flask")
                }

                NavigationLink(value: Destinations.bugReport) {
                    Label("Report a problem", systemImage: "ladybug")
                }
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $isShowingWidgetGallery) {
            WidgetGallerySheet()
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            reserveUpcomingCharges = dependencies.reservedChargesPreferenceRepository
                .isReserveUpcomingChargesEnabled()
            guard viewModel == nil else { return }
            let vm = SettingsViewModel(
                periodRepo: dependencies.periodRepository,
                transactionRepo: dependencies.transactionRepository,
                categoryRepo: dependencies.categoryRepository,
                savingsPocketRepo: dependencies.savingsPocketRepository,
                savingsPreferencesRepo: dependencies.savingsPreferencesRepository,
                recurrentOccurrenceRepo: dependencies.recurrentOccurrenceRepository,
                splitModePreferenceRepo: dependencies.splitModePreferenceRepository,
                creditCardPreferenceRepo: dependencies.creditCardPreferenceRepository
            )
            viewModel = vm
            if let existing = vm.savingsPreferences.savingsGoalAmount {
                goalAmountText = "\(existing)"
            }
        }
        // The import can leave nothing running — the file brought no budget,
        // or the one it brought had already ended. Ask rather than dumping the
        // user back into an editor with no budget behind it.
        .alert("No budget running", isPresented: Binding(
            get: { viewModel?.needsBudgetSetup ?? false },
            set: { if !$0 { viewModel?.needsBudgetSetup = false } }
        )) {
            Button("Set one up") {
                viewModel?.needsBudgetSetup = false
                router.shouldPresentNewBudgetSheet = true
                router.popToRoot()
            }
            Button("Later", role: .cancel) { viewModel?.needsBudgetSetup = false }
        } message: {
            Text("This backup didn't leave an active budget. Set one up to start tracking again.")
        }
        .sheet(item: Binding(
            get: { viewModel?.pendingImport },
            set: { if $0 == nil { viewModel?.cancelImport() } }
        )) { pending in
            if let viewModel {
                ImportPreviewSheet(preview: pending.preview, viewModel: viewModel)
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel?.exportedFileURL != nil },
            set: { isPresented in if !isPresented { viewModel?.exportedFileURL = nil } }
        )) {
            if let url = viewModel?.exportedFileURL {
                ActivityShareSheet(activityItems: [url])
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText],
            onCompletion: { result in
                switch result {
                case .success(let url):
                    Task { await viewModel?.prepareImport(from: url) }
                case .failure(let error):
                    viewModel?.errorMessage = error.localizedDescription
                }
            }
        )
        .alert("Your card's cutoff day", isPresented: $showCutoffPrompt) {
            TextField("Day of month (1-31)", text: $cutoffDayInput)
                .keyboardType(.numberPad)
            Button("Save") {
                if let day = Int(cutoffDayInput), (1...31).contains(day) {
                    creditCardCutoffDay = day
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter the day of the month your credit card cuts off.")
        }
    }

    /// A blank field clears the goal. Anything that doesn't parse is left
    /// alone rather than silently wiping what was already set.
    private func commitGoalAmount(_ viewModel: SettingsViewModel) {
        var updated = viewModel.savingsPreferences
        let trimmed = goalAmountText.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            updated.savingsGoalAmount = nil
        } else if let value = Decimal(string: CurrencyInputFormatter.stripFormatting(trimmed)),
                  value > 0 {
            updated.savingsGoalAmount = value
        } else {
            return
        }

        viewModel.updateSavingsPreferences(updated)
    }
}

#Preview {
    NavigationStack {
        SettingsView()
            .environment(ThemeManager())
    }

}

/// What a backup file holds, shown before any of it is applied.
private struct ImportPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let preview: ImportBackupPreview
    let viewModel: SettingsViewModel

    private var currencySymbol: String {
        Currency.find(byCode: preview.currencyCode)?.symbol ?? "$"
    }

    var body: some View {
        NavigationStack {
            Form {
                if preview.replacesActiveBudget {
                    Section {
                        Label(
                            "This file carries a budget of its own. Importing it replaces the one you're using now.",
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.footnote)
                        .foregroundStyle(Color.minus.expensePill)
                    }
                }

                Section("The budget in this file") {
                    if let total = preview.budgetTotal {
                        row("Total", amountText(total))
                    }
                    row("Currency", preview.currencyCode)
                    if let start = preview.periodStart {
                        row("Starts", Self.dateFormatter.string(from: start))
                    }
                    if let end = preview.periodEnd {
                        row("Ends", Self.dateFormatter.string(from: end))
                    } else if preview.replacesActiveBudget {
                        // An open budget writes no end date at all.
                        row("Ends", String(localized: "No end date"))
                    }
                }

                Section("What comes in") {
                    row("Transactions this period", "\(preview.currentPeriodTransactions)")
                    row("Transactions in total", "\(preview.totalTransactions)")
                    row("Recurring payments", "\(preview.recurringPayments)")
                    row("Completed periods", "\(preview.completedPeriods)")
                    if preview.savingsPockets > 0 {
                        row("Savings pockets", "\(preview.savingsPockets)")
                    }
                    if preview.resolvedOccurrences > 0 {
                        row("Resolved charges", "\(preview.resolvedOccurrences)")
                    }
                }

                if preview.discardedRows > 0 {
                    Section {
                        Label(
                            preview.discardedRows == 1
                                ? String(localized: "1 row can't be read and would be left out.")
                                : String(localized: "\(preview.discardedRows) rows can't be read and would be left out."),
                            systemImage: "xmark.octagon"
                        )
                        .font(.footnote)
                        .foregroundStyle(Color.minus.destructive)

                        if preview.isBlocked {
                            Text("Since this file would also replace your current budget, it won't be imported — you'd be trading what you have for an incomplete copy.")
                                .font(.footnote)
                                .foregroundStyle(Color.minus.textSecondary)
                        }
                    }
                }

                Section {
                    Button("Import") {
                        Task {
                            await viewModel.confirmImport()
                            dismiss()
                        }
                    }
                    .disabled(preview.isBlocked || preview.isEmpty)

                    Button("Cancel", role: .cancel) {
                        viewModel.cancelImport()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Review this backup")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(Color.minus.textSecondary)
        }
    }

    private func amountText(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return "\(currencySymbol)\(formatter.string(from: value as NSDecimalNumber) ?? "0")"
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()
}
