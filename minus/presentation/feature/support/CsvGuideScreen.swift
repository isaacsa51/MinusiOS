//
//  CsvGuideScreen.swift
//  minus
//

import SwiftUI

/// What the CSV backup is and how to move it between the two apps. Worth its
/// own screen now that the format is shared byte for byte with Android.
struct CsvGuideScreen: View {
    var body: some View {
        List {
            Section {
                Text("Your backup is a single CSV file. The Android app reads and writes exactly the same one, so you can move between the two without losing anything.")
                    .font(.system(size: 15))
            }

            Section("Moving to another device") {
                step(1, "Export a backup", "Settings → Export CSV backup. Save or send the file wherever suits you.")
                step(2, "Open it on the other device", "Settings → Import CSV backup, and pick the file.")
                step(3, "Check what's coming in", "You'll see what the file holds before anything is applied, including whether it replaces the budget you're using now.")
            }

            Section("What travels") {
                bullet("Every transaction, with its category, note, recurrence and credit-card flag.")
                bullet("The budget you're on now, plus every period you've closed.")
                bullet("Savings pockets and the recurring charges you've already paid or skipped.")
                bullet("Your credit-card cut-off day and how the daily amount is split.")
            }

            Section {
                bullet("Which theme and accent you picked, and the other app-only settings.")
                bullet("Hints you've dismissed.")
            } header: {
                Text("What doesn't")
            } footer: {
                Text("These are per-device preferences rather than your data, so each install keeps its own.")
            }

            Section("Worth knowing") {
                bullet("Importing a backup that carries a budget replaces the one you're using. The old one isn't deleted — it closes and becomes a past period.")
                bullet("Importing the same file twice is safe: transactions are matched by id and updated rather than duplicated.")
                bullet("A file the app can't fully read won't be imported if it would also replace your budget — trading what you have for an incomplete copy isn't worth it.")
            }
        }
        .navigationTitle("CSV backups")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.minus.primaryAction)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.minus.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private func bullet(_ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(Color.minus.textSecondary.opacity(0.5))
                .frame(width: 5, height: 5)
                .padding(.top, 7)
            Text(text)
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    NavigationStack { CsvGuideScreen() }
}
