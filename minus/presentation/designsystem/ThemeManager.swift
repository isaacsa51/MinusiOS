//
//  ThemeManager.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 10/05/26.
//

import SwiftUI

@Observable
final class ThemeManager {
    private static let modeKey = "app_theme_mode"
    private static let schemeKey = "app_color_scheme"
    private static let amoledKey = "app_amoled_enabled"

    var selectedMode: AppThemeMode {
        didSet { UserDefaults.standard.set(selectedMode.rawValue, forKey: Self.modeKey) }
    }

    var selectedScheme: AppColorScheme {
        didSet {
            UserDefaults.standard.set(selectedScheme.rawValue, forKey: Self.schemeKey)
            applyTheme()
        }
    }

    var isAmoledEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isAmoledEnabled, forKey: Self.amoledKey)
            applyTheme()
        }
    }

    /// Bumped whenever the palette changes. `Color.minus` is a plain global —
    /// nothing observes it — so the root view keys off this to rebuild the
    /// tree once, instead of every view in the app having to watch the theme.
    private(set) var revision = 0

    init(defaults: UserDefaults = .standard) {
        selectedMode = AppThemeMode(rawValue: defaults.string(forKey: Self.modeKey) ?? "") ?? .system
        selectedScheme = AppColorScheme(rawValue: defaults.string(forKey: Self.schemeKey) ?? "") ?? .brand
        isAmoledEnabled = defaults.bool(forKey: Self.amoledKey)

        // Straight assignment rather than `applyTheme()`: this runs before the
        // first frame, so there is nothing to redraw yet.
        Color.minus = MinusTheme(scheme: selectedScheme, isAmoled: isAmoledEnabled)
    }

    var colorScheme: ColorScheme? {
        selectedMode.colorScheme
    }

    /// The theme as it would look with a given scheme, for the preview on the
    /// appearance screen — without committing to it.
    func theme(previewing scheme: AppColorScheme) -> MinusTheme {
        MinusTheme(scheme: scheme, isAmoled: isAmoledEnabled)
    }

    private func applyTheme() {
        Color.minus = MinusTheme(scheme: selectedScheme, isAmoled: isAmoledEnabled)
        revision += 1
    }
}
