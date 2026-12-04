//
//  AppearanceScreen.swift
//  minus
//

import SwiftUI

/// Theme, accent and AMOLED, with a mock of the app's own surfaces above the
/// controls so a choice can be judged before it's applied everywhere.
struct AppearanceScreen: View {
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        @Bindable var themeManager = themeManager

        Form {
            Section {
                AppearancePreview(theme: themeManager.theme(previewing: themeManager.selectedScheme))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section("Theme") {
                Picker("Appearance", selection: $themeManager.selectedMode) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Accent") {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                    spacing: 14
                ) {
                    ForEach(AppColorScheme.allCases) { scheme in
                        SchemeSwatch(
                            scheme: scheme,
                            isSelected: themeManager.selectedScheme == scheme,
                            onTap: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    themeManager.selectedScheme = scheme
                                }
                            }
                        )
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Toggle("Pure black background", isOn: $themeManager.isAmoledEnabled)
            } footer: {
                Text("Uses true black in dark mode, which an OLED screen can leave switched off entirely. Cards stay a shade lighter so they're still readable against it.")
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A miniature of the surfaces the accent actually lands on.
private struct AppearancePreview: View {
    let theme: MinusTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Left today")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                Text(verbatim: "$420")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.success)
            }

            Text(verbatim: "$1,280.50")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(theme.textPrimary)

            ProgressView(value: 0.62)
                .tint(theme.primaryAction)

            HStack(spacing: 8) {
                Text("Groceries")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.primaryAction)
                    .clipShape(Capsule())

                Text("Transport")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.surfaceSecondary)
                    .clipShape(Capsule())

                Spacer()
            }
        }
        .padding(18)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(theme.background)
    }
}

private struct SchemeSwatch: View {
    let scheme: AppColorScheme
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(scheme.accent)
                        .frame(width: 38, height: 38)

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .overlay {
                    Circle()
                        .stroke(Color.minus.textPrimary.opacity(isSelected ? 0.8 : 0), lineWidth: 2)
                        .padding(-4)
                }

                Text(scheme.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.minus.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(scheme.displayName)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

#Preview {
    NavigationStack {
        AppearanceScreen()
            .environment(ThemeManager())
    }
}
