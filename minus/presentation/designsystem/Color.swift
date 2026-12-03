//
//  Color.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 10/05/26.
//

import SwiftUI

extension Color {
    static let minus = MinusTheme()
}

struct MinusTheme {
    // main colors
    let background = Color(uiColor: .systemBackground)
    let surface = Color(uiColor: .secondarySystemBackground)
    let surfaceSecondary = Color(uiColor: .tertiarySystemBackground)

    // accents
    let primaryAction = Color(red: 0.19, green: 0.72, blue: 0.39)
    let success = Color(red: 0.29, green: 0.86, blue: 0.48)
    let destructive = Color.red

    // texts
    let textPrimary = Color.primary
    let textSecondary = Color.secondary

    // monthly summary pills, shown by the history when the budget is open
    let incomePill = Color(red: 0.08, green: 0.38, blue: 0.68)
    let expensePill = Color(red: 0.64, green: 0.24, blue: 0.11)
    let netPill = Color(red: 0.31, green: 0.38, blue: 0.09)

    // utilities
    let divider = Color.primary.opacity(0.15)
}
