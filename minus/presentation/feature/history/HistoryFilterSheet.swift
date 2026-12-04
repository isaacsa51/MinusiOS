//
//  HistoryFilterSheet.swift
//  minus
//

import SwiftUI

/// Narrowing the history by things the search box can't express: a span of
/// dates, the kind of row, and which categories.
struct HistoryFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: HistoryViewModel

    @State private var usesDateRange = false
    @State private var from = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var to = Date()
    @State private var kinds: Set<TransactionKind> = []
    @State private var categories: Set<String> = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Limit to a date range", isOn: $usesDateRange.animation())

                    if usesDateRange {
                        DatePicker("From", selection: $from, displayedComponents: .date)
                        DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
                    }
                } header: {
                    Text("When")
                }

                Section("Kind") {
                    ForEach(TransactionKind.allCases) { kind in
                        toggleRow(kind.displayName, isOn: kinds.contains(kind)) {
                            if kinds.contains(kind) { kinds.remove(kind) } else { kinds.insert(kind) }
                        }
                    }
                }

                if !viewModel.availableCategories.isEmpty {
                    Section("Categories") {
                        ForEach(viewModel.availableCategories, id: \.self) { name in
                            toggleRow(name, isOn: categories.contains(name)) {
                                if categories.contains(name) {
                                    categories.remove(name)
                                } else {
                                    categories.insert(name)
                                }
                            }
                        }
                    }
                }

                Section {
                    Button("Clear all", role: .destructive) {
                        usesDateRange = false
                        kinds = []
                        categories = []
                    }
                    .disabled(!usesDateRange && kinds.isEmpty && categories.isEmpty)
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        apply()
                        dismiss()
                    }
                }
            }
            // Opens showing what is already applied, so adjusting a filter
            // doesn't mean rebuilding it from nothing.
            .onAppear(perform: seedFromCurrentFilter)
        }
    }

    private func toggleRow(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .foregroundStyle(Color.minus.textPrimary)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.minus.primaryAction)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func seedFromCurrentFilter() {
        let current = viewModel.sheetFilter
        kinds = current.kinds
        categories = current.categories

        if let range = current.dateRange {
            usesDateRange = true
            from = range.lowerBound
            to = range.upperBound
        }
    }

    private func apply() {
        let calendar = Calendar.current
        var filter = HistoryFilter()

        if usesDateRange {
            let lower = calendar.startOfDay(for: from)
            let upper = calendar.startOfDay(for: to)
            // The pickers can't produce an inverted span, but a stored one
            // from an earlier session could.
            filter.dateRange = lower <= upper ? lower...upper : upper...lower
        }
        filter.kinds = kinds
        filter.categories = categories

        viewModel.sheetFilter = filter
    }
}
