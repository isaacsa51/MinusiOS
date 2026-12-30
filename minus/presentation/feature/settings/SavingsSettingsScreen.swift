//
//  SavingsSettingsScreen.swift
//  minus
//

import SwiftUI

/// How the budget is split, and what the savings are for.
struct SavingsSettingsScreen: View {
    @Environment(\.dependencies) private var dependencies
    @State private var viewModel: SavingsSettingsViewModel?
    @State private var goalText = ""
    @FocusState private var isGoalFocused: Bool

    var body: some View {
        Form {
            if let viewModel {
                splitSection(viewModel)
                goalSection(viewModel)
            }
        }
        .navigationTitle("Savings")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        // The decimal pad has no return key, so this is the only way to say
        // "done" on an iPhone.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isGoalFocused = false }
            }
        }
        .onChange(of: isGoalFocused) { _, isFocused in
            if !isFocused { commitGoal() }
        }
        // Going back with the keyboard still up never drops the focus first.
        .onDisappear { commitGoal() }
        .onAppear {
            guard viewModel == nil else { return }
            let vm = SavingsSettingsViewModel(
                preferencesRepo: dependencies.savingsPreferencesRepository,
                pocketRepo: dependencies.savingsPocketRepository
            )
            viewModel = vm
            goalText = GoalAmountText.text(for: vm.preferences.savingsGoalAmount, locale: .current)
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

    private func splitSection(_ viewModel: SavingsSettingsViewModel) -> some View {
        let preferences = viewModel.preferences

        return Section {
            Picker("Split", selection: Binding(
                get: { preferences.preset },
                set: { viewModel.selectPreset($0) }
            )) {
                ForEach(SavingsSplitPreset.allCases, id: \.self) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }

            CategoryShareBar(shares: [
                share(String(localized: "Needs"), preferences.needsPct, colorIndex: 0),
                share(String(localized: "Wants"), preferences.wantsPct, colorIndex: 1),
                share(String(localized: "Savings"), preferences.savingsPct, colorIndex: 2)
            ])
            .padding(.vertical, 6)

            if preferences.preset == .custom {
                Stepper(
                    "Savings \(preferences.savingsPct)%",
                    value: Binding(
                        get: { preferences.savingsPct },
                        set: { viewModel.setSavingsPct($0) }
                    ),
                    in: 0...100,
                    step: 5
                )
            }
        } footer: {
            Text("The share of your budget Analytics measures you against.")
        }
    }

    private func goalSection(_ viewModel: SavingsSettingsViewModel) -> some View {
        Section {
            LabeledContent("Goal") {
                TextField("None", text: $goalText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($isGoalFocused)
                    .onSubmit { commitGoal() }
            }

            // A deadline means nothing without something to reach.
            if viewModel.hasGoal {
                Toggle("Deadline", isOn: Binding(
                    get: { viewModel.preferences.savingsGoalMonths != nil },
                    set: { viewModel.setGoalPeriods($0 ? SavingsSettingsViewModel.defaultGoalPeriods : nil) }
                ))
                .tint(Color.minus.primaryAction)

                if let periods = viewModel.preferences.savingsGoalMonths {
                    Stepper(
                        periods == 1
                            ? String(localized: "Over 1 period")
                            : String(localized: "Over \(periods) periods"),
                        value: Binding(
                            get: { periods },
                            set: { viewModel.setGoalPeriods($0) }
                        ),
                        in: 1...60
                    )
                }
            }
        } footer: {
            Text("A goal also creates a savings pocket to put money into.")
        }
        .animation(.default, value: viewModel.preferences)
    }

    private func share(_ name: String, _ percentage: Int, colorIndex: Int) -> CategoryShare {
        CategoryShare(
            name: name,
            amount: Decimal(percentage),
            amountText: "\(percentage)%",
            color: .categorical(at: colorIndex)
        )
    }

    private func commitGoal() {
        guard let viewModel else { return }
        viewModel.commitGoal(goalText)
        goalText = GoalAmountText.text(for: viewModel.preferences.savingsGoalAmount, locale: .current)
    }
}
