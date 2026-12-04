//
//  AppColorScheme.swift
//  minus
//

import SwiftUI

/// The accent the app is tinted with. Android offers eighteen of these; this
/// is the subset that reads well against both the light and the dark
/// background without needing a per-scheme pair of shades.
enum AppColorScheme: String, CaseIterable, Identifiable {
    /// The original green the app shipped with.
    case brand
    case blue
    case purple
    case pink
    case orange
    case teal
    case red
    case graphite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .brand: return String(localized: "Default")
        case .blue: return String(localized: "Blue")
        case .purple: return String(localized: "Purple")
        case .pink: return String(localized: "Pink")
        case .orange: return String(localized: "Orange")
        case .teal: return String(localized: "Teal")
        case .red: return String(localized: "Red")
        case .graphite: return String(localized: "Graphite")
        }
    }

    /// Buttons, the budget pill, progress bars.
    var accent: Color {
        switch self {
        case .brand: return Color(red: 0.19, green: 0.72, blue: 0.39)
        case .blue: return Color(red: 0.16, green: 0.50, blue: 0.86)
        case .purple: return Color(red: 0.48, green: 0.35, blue: 0.82)
        case .pink: return Color(red: 0.85, green: 0.31, blue: 0.56)
        case .orange: return Color(red: 0.90, green: 0.49, blue: 0.13)
        case .teal: return Color(red: 0.11, green: 0.63, blue: 0.62)
        case .red: return Color(red: 0.83, green: 0.26, blue: 0.24)
        case .graphite: return Color(red: 0.40, green: 0.44, blue: 0.48)
        }
    }

    /// A brighter companion for figures that are doing well — kept distinct
    /// from `accent` so a filled bar and the number above it don't merge.
    var accentBright: Color {
        switch self {
        case .brand: return Color(red: 0.29, green: 0.86, blue: 0.48)
        case .blue: return Color(red: 0.33, green: 0.68, blue: 0.97)
        case .purple: return Color(red: 0.64, green: 0.52, blue: 0.95)
        case .pink: return Color(red: 0.96, green: 0.48, blue: 0.70)
        case .orange: return Color(red: 0.98, green: 0.67, blue: 0.31)
        case .teal: return Color(red: 0.25, green: 0.80, blue: 0.78)
        case .red: return Color(red: 0.95, green: 0.45, blue: 0.42)
        case .graphite: return Color(red: 0.58, green: 0.63, blue: 0.68)
        }
    }
}
