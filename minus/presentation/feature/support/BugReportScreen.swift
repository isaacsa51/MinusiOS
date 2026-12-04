//
//  BugReportScreen.swift
//  minus
//

import SwiftUI

/// Gathers the details a bug report needs and hands them over. It doesn't send
/// anything anywhere: there's no address to send to, and inventing one would
/// drop reports into a hole.
struct BugReportScreen: View {
    @Environment(\.dependencies) private var dependencies

    @State private var whatHappened = ""
    @State private var diagnostics = Diagnostics.empty
    @State private var isSharing = false
    @State private var didCopy = false

    var body: some View {
        Form {
            Section {
                TextField("What went wrong?", text: $whatHappened, axis: .vertical)
                    .lineLimit(4...10)
            } header: {
                Text("What happened")
            } footer: {
                Text("What you did, what you expected, and what happened instead.")
            }

            Section("What gets included") {
                row("App", diagnostics.appVersion)
                row("System", diagnostics.systemVersion)
                row("Device", diagnostics.model)
                row("Budget periods", "\(diagnostics.periodCount)")
                row("Transactions", "\(diagnostics.transactionCount)")
                row("Active budget", diagnostics.activeBudgetDescription)
            }

            Section {
                Button {
                    UIPasteboard.general.string = report
                    withAnimation { didCopy = true }
                } label: {
                    Label(didCopy ? "Copied" : "Copy report", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                }

                Button {
                    isSharing = true
                } label: {
                    Label("Share report", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("No amounts, categories or notes are included — only the counts above.")
            }
        }
        .navigationTitle("Report a problem")
        .navigationBarTitleDisplayMode(.inline)
        .task { diagnostics = await Diagnostics.gather(from: dependencies) }
        .sheet(isPresented: $isSharing) {
            ActivityShareSheet(activityItems: [report])
        }
    }

    private var report: String {
        """
        \(whatHappened.trimmingCharacters(in: .whitespacesAndNewlines))

        ---
        App: \(diagnostics.appVersion)
        System: \(diagnostics.systemVersion)
        Device: \(diagnostics.model)
        Periods: \(diagnostics.periodCount)
        Transactions: \(diagnostics.transactionCount)
        Active budget: \(diagnostics.activeBudgetDescription)
        """
    }

    private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(Color.minus.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }

    /// Counts and versions only. A report that carried amounts or category
    /// names would be the user's finances, pasted wherever they share it.
    struct Diagnostics {
        let appVersion: String
        let systemVersion: String
        let model: String
        let periodCount: Int
        let transactionCount: Int
        let activeBudgetDescription: String

        static let empty = Diagnostics(
            appVersion: "—", systemVersion: "—", model: "—",
            periodCount: 0, transactionCount: 0, activeBudgetDescription: "—"
        )

        static func gather(from dependencies: AppDependencies) async -> Diagnostics {
            let bundle = Bundle.main
            let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "?"

            let periods = (try? await dependencies.periodRepository.getAllPeriods()) ?? []
            let transactions = (try? await dependencies.transactionRepository.getAllTransactions()) ?? []
            let active = try? await dependencies.periodRepository.getActivePeriod()

            return Diagnostics(
                appVersion: "\(version) (\(build))",
                systemVersion: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
                model: UIDevice.current.model,
                periodCount: periods.count,
                transactionCount: transactions.count,
                activeBudgetDescription: active.map {
                    "\($0.periodType.rawValue), \($0.daysInPeriod) days, \($0.dailyMode.rawValue)"
                } ?? String(localized: "None")
            )
        }
    }
}
