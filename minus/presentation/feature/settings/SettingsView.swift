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
    @AppStorage("invertHistoryOrder") private var invertHistoryOrder = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: SettingsViewModel?
    @State private var isShowingWidgetGallery = false
    @State private var showFileImporter = false
    @State private var reserveUpcomingCharges = false
    @State private var savings = SavingsPreferences.default
    @State private var notifications: NotificationPermission?
    @State private var versionTaps = 0
    @State private var lastVersionTap = Date.distantPast
    @State private var isConfirmingDemo = false

    var body: some View {
        List {
            generalSection
            expenseSection
            budgetSection
            historySection
            dataSection
            helpSection
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .minusTapFeedback(trigger: isConfirmingDemo)
        .alert("Load demo data?", isPresented: $isConfirmingDemo) {
            Button("Replace my period", role: .destructive) {
                Task {
                    if await viewModel?.loadDemo() == true { router.popToRoot() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your current period is deleted, with its expenses, income and planned expenses, and a sample one with its own history takes its place. Your finished periods stay. This can't be undone, so export a backup first if you want your period back later.")
        }
        .sheet(isPresented: $isShowingWidgetGallery) {
            WidgetGallerySheet()
        }
        // Runs again on the way back from another screen, which may have
        // changed what the rows summarize.
        .task {
            reserveUpcomingCharges = dependencies.reservedChargesPreferenceRepository
                .isReserveUpcomingChargesEnabled()
            savings = dependencies.savingsPreferencesRepository.getSavingsPreferences()
            guard viewModel == nil else { return }
            viewModel = SettingsViewModel(
                periodRepo: dependencies.periodRepository,
                transactionRepo: dependencies.transactionRepository,
                categoryRepo: dependencies.categoryRepository,
                savingsPocketRepo: dependencies.savingsPocketRepository,
                recurrentOccurrenceRepo: dependencies.recurrentOccurrenceRepository,
                splitModePreferenceRepo: dependencies.splitModePreferenceRepository,
                creditCardPreferenceRepo: dependencies.creditCardPreferenceRepository
            )
        }
        // The permission is changed outside the app, so it's read again every
        // time the app comes back to the front.
        .task(id: scenePhase) {
            notifications = await NotificationPermission.current()
        }
        .alert(
            viewModel?.notice?.title ?? "",
            isPresented: Binding(
                get: { viewModel?.notice != nil },
                set: { if !$0 { viewModel?.notice = nil } }
            ),
            presenting: viewModel?.notice
        ) { notice in
            // The import can leave nothing running — the file brought no
            // budget, or the one it brought had already ended. Ask rather than
            // dumping the user back into an editor with no budget behind it.
            if notice.needsBudgetSetup {
                Button("Set one up") {
                    router.shouldPresentNewBudgetSheet = true
                    router.popToRoot()
                }
                Button("Later", role: .cancel) {}
            } else {
                Button("OK") {}
            }
        } message: { notice in
            Text(notice.message)
        }
        .sheet(
            item: Binding(
                get: { viewModel?.pendingImport },
                set: { if $0 == nil { viewModel?.cancelImport() } }
            ),
            // The import waits for the sheet to go: an alert can't come up
            // while another presentation is on its way out.
            onDismiss: { Task { await viewModel?.runApprovedImport() } }
        ) { pending in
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
                    viewModel?.notice = .failure(error)
                }
            }
        )
    }

    // MARK: - Sections

    private var generalSection: some View {
        Section("General") {
            NavigationLink(value: Destinations.appearance) {
                SettingsRow(
                    "Appearance", systemImage: "paintpalette",
                    value: themeManager.selectedScheme.displayName
                )
            }

            Button {
                Task {
                    await notifications?.change()
                    notifications = await NotificationPermission.current()
                }
            } label: {
                SettingsRow("Notifications", systemImage: "bell", value: notificationsText)
            }
            .disabled(notifications == nil)

            Button {
                isShowingWidgetGallery = true
            } label: {
                SettingsRow("Widgets", systemImage: "square.grid.2x2")
            }
        }
    }

    private var notificationsText: String? {
        switch notifications {
        case .on: return String(localized: "On")
        case .off: return String(localized: "Off")
        case .notAsked: return String(localized: "Not set")
        case nil: return nil
        }
    }

    private var expenseSection: some View {
        Section {
            Toggle(isOn: $useTransactionNotes) {
                SettingsLabel("Add notes to transactions", systemImage: "note.text")
            }
            .tint(Color.minus.primaryAction)

            Toggle(isOn: $useCreditCardPayments.animation()) {
                SettingsLabel("Use credit card payments", systemImage: "creditcard")
            }
            .tint(Color.minus.primaryAction)

            if useCreditCardPayments {
                Picker(selection: $creditCardCutoffDay) {
                    Text("Not set").tag(0)
                    ForEach(1...31, id: \.self) { day in
                        Text(verbatim: "\(day)").tag(day)
                    }
                } label: {
                    SettingsLabel("Cutoff day", systemImage: "calendar")
                }
            }
        } header: {
            Text("Recording expenses")
        } footer: {
            Text("Notes you've already written stay visible in the history if you turn them off. Card charges are tracked by your card's cutoff day.")
        }
    }

    private var budgetSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { reserveUpcomingCharges },
                set: { newValue in
                    reserveUpcomingCharges = newValue
                    dependencies.reservedChargesPreferenceRepository
                        .setReserveUpcomingChargesEnabled(newValue)
                }
            )) {
                SettingsLabel("Reserve upcoming charges", systemImage: "lock")
            }
            .tint(Color.minus.primaryAction)

            NavigationLink(value: Destinations.savings) {
                SettingsRow(
                    "Savings", systemImage: "banknote",
                    value: "\(savings.preset.displayName) · \(savings.savingsPct)%"
                )
            }
        } header: {
            Text("Budget")
        } footer: {
            Text("Reserving sets aside the period's recurring charges from day one, so you only see what's truly free to spend.")
        }
    }

    private var historySection: some View {
        Section {
            Toggle(isOn: $showPastPeriodExpenses) {
                SettingsLabel("Show past period expenses", systemImage: "clock.arrow.circlepath")
            }
            .tint(Color.minus.primaryAction)

            Toggle(isOn: $invertHistoryOrder) {
                SettingsLabel("Oldest first", systemImage: "arrow.up.arrow.down")
            }
            .tint(Color.minus.primaryAction)
        } header: {
            Text("History")
        } footer: {
            Text("Lists the history from the oldest day down, instead of starting with today.")
        }
    }

    private var dataSection: some View {
        Section {
            Button {
                Task { await viewModel?.exportCSV() }
            } label: {
                SettingsRow(
                    "Export CSV backup", systemImage: "square.and.arrow.up",
                    isBusy: viewModel?.isExporting == true
                )
            }
            .disabled(viewModel == nil || viewModel?.isExporting == true)

            Button {
                showFileImporter = true
            } label: {
                SettingsRow(
                    "Import CSV backup", systemImage: "square.and.arrow.down",
                    isBusy: viewModel?.isImporting == true
                )
            }
            .disabled(viewModel == nil || viewModel?.isImporting == true)

            NavigationLink(value: Destinations.csvGuide) {
                SettingsRow("How CSV backups work", systemImage: "questionmark.circle")
            }
        } header: {
            Text("Data")
        } footer: {
            Text("Backups also work with the Android app.")
        }
    }

    private var helpSection: some View {
        Section("Help") {
            NavigationLink(value: Destinations.bugReport) {
                SettingsRow("Report a problem", systemImage: "ladybug")
            }

            NavigationLink(value: Destinations.featureLab) {
                SettingsRow("Feature lab", systemImage: "flask")
            }

            SettingsRow(
                "Version", systemImage: "info.circle", value: AppVersion.displayName,
                isBusy: viewModel?.isLoadingDemo == true
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: countVersionTap)
        }
    }

    /// Tapping the version eight times in a row offers the demo data. A pause
    /// starts the count again, so stray taps never add up to it.
    private func countVersionTap() {
        let now = Date()
        versionTaps = now.timeIntervalSince(lastVersionTap) < 2 ? versionTaps + 1 : 1
        lastVersionTap = now

        guard versionTaps >= 8, viewModel?.isLoadingDemo == false else { return }
        versionTaps = 0
        isConfirmingDemo = true
    }
}

/// One line of the settings list: what it is, and what it's set to.
private struct SettingsRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    var value: String?
    var isBusy = false

    init(_ title: LocalizedStringKey, systemImage: String, value: String? = nil, isBusy: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.value = value
        self.isBusy = isBusy
    }

    var body: some View {
        LabeledContent {
            if isBusy {
                ProgressView()
            } else if let value {
                Text(value).foregroundStyle(Color.minus.textSecondary)
            }
        } label: {
            SettingsLabel(title, systemImage: systemImage)
        }
    }
}

/// The icon and name on their own, for toggles and pickers, which place their
/// control themselves.
private struct SettingsLabel: View {
    let title: LocalizedStringKey
    let systemImage: String

    init(_ title: LocalizedStringKey, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title).foregroundStyle(Color.minus.textPrimary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(Color.minus.primaryAction)
        }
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
                        viewModel.approveImport()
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
