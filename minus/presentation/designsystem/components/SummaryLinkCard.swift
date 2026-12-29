//
//  SummaryLinkCard.swift
//  minus
//

import SwiftUI

/// A figure that opens the screen explaining it.
struct SummaryLinkCard: View {
    let value: String
    let title: LocalizedStringKey
    var tint: Color = Color.minus.primaryAction
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(value)
                        .font(.title.weight(.bold))
                        .foregroundStyle(Color.minus.textPrimary)
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(Color.minus.textSecondary)
                }
                Spacer(minLength: 12)
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.minus.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(20)
            .background(tint.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A name's first letter on its own colour.
struct InitialAvatar: View {
    let name: String
    let color: Color

    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 40

    var body: some View {
        Text(name.prefix(1).uppercased())
            .font(.headline)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.2))
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// Up to a few coloured dots and a count of the ones that didn't fit.
struct OverflowDots: View {
    let colors: [Color]
    var limit = 3
    var dotSize: CGFloat = 6

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(colors.prefix(limit).enumerated()), id: \.offset) { _, color in
                Circle().fill(color).frame(width: dotSize, height: dotSize)
            }
            if colors.count > limit {
                Text(verbatim: "+\(colors.count - limit)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.minus.textSecondary)
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
