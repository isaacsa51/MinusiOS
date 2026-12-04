//
//  WidgetGallerySheet.swift
//  minus
//

import SwiftUI

/// What the app offers on the Home Screen, and how to put it there. Lists only
/// what's actually built — a gallery promising a widget that doesn't exist is
/// worse than no gallery.
struct WidgetGallerySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Touch and hold the Home Screen, tap Edit → Add Widget, then look for minus.")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.minus.textSecondary)
                }

                Section("Available") {
                    widget(
                        icon: "chart.pie",
                        name: "Budget overview",
                        sizes: "Medium",
                        detail: "What's left today and across the period, with how far through it you are."
                    )
                    widget(
                        icon: "calendar",
                        name: "Spending calendar",
                        sizes: "Large",
                        detail: "A heat map of the period, darker on the days you spent more."
                    )
                    widget(
                        icon: "sum",
                        name: "This month",
                        sizes: "Small · Medium",
                        detail: "What the current month adds up to so far."
                    )
                    widget(
                        icon: "hourglass",
                        name: "Days remaining",
                        sizes: "Small",
                        detail: "How many days the budget still has to cover."
                    )
                }
            }
            .navigationTitle("Widgets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func widget(
        icon: String,
        name: LocalizedStringKey,
        sizes: LocalizedStringKey,
        detail: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.minus.primaryAction)
                .frame(width: 40, height: 40)
                .background(Color.minus.primaryAction.opacity(0.18))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 16, weight: .semibold))
                Text(sizes)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.minus.primaryAction)
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.minus.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    WidgetGallerySheet()
}
