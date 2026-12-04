//
//  Color.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 10/05/26.
//

import SwiftUI

extension Color {
    /// The live theme, read in a few hundred places. It is a `var` because the
    /// appearance screen can change it: `ThemeManager` swaps the whole struct
    /// and then forces a redraw, rather than every call site observing it.
    nonisolated(unsafe) static var minus = MinusTheme()
}

struct MinusTheme {
    let scheme: AppColorScheme
    /// True black instead of the system's near-black, for OLED screens.
    let isAmoled: Bool

    init(scheme: AppColorScheme = .brand, isAmoled: Bool = false) {
        self.scheme = scheme
        self.isAmoled = isAmoled
    }

    // main colors
    var background: Color {
        guard isAmoled else { return Color(uiColor: .systemBackground) }
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? .black : .systemBackground
        })
    }

    var surface: Color {
        guard isAmoled else { return Color(uiColor: .secondarySystemBackground) }
        // Not black as well: the cards have to stay readable against a black
        // background, which is exactly what AMOLED takes away.
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.08, alpha: 1)
                : .secondarySystemBackground
        })
    }

    var surfaceSecondary: Color {
        guard isAmoled else { return Color(uiColor: .tertiarySystemBackground) }
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.14, alpha: 1)
                : .tertiarySystemBackground
        })
    }

    // accents
    var primaryAction: Color { scheme.accent }
    var success: Color { scheme.accentBright }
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
