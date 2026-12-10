//
//  SurplusDecisionPad.swift
//  minus
//

import SwiftUI

/// Replaces the numpad when an `ASK_ME` period has unused budget waiting on a
/// call from the user.
struct SurplusDecisionPad: View {
    let amount: String
    let onSpread: () -> Void
    let onCarry: () -> Void
    let onCancel: () -> Void

    /// Bumped on every press so `minusTapFeedback` fires again even when the
    /// same button is hit twice in a row.
    @State private var taps = 0

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(String(localized: "Unused budget"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.minus.textSecondary)

                Text(amount)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.minus.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            choice(
                title: String(localized: "Spread over remaining days"),
                detail: String(localized: "Raises every day left in the period a little."),
                icon: "arrow.left.and.right",
                action: onSpread
            )

            choice(
                title: String(localized: "Carry over to today"),
                detail: String(localized: "Adds the whole amount to today's budget."),
                icon: "arrow.down.to.line",
                action: onCarry
            )

            Button {
                taps += 1
                onCancel()
            } label: {
                Text(String(localized: "Decide later"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.minus.textSecondary)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .minusTapFeedback(trigger: taps)
    }

    private func choice(
        title: String,
        detail: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.minus.primaryAction)
                    .frame(width: 44, height: 44)
                    .background(Color.minus.primaryAction.opacity(0.18))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.minus.textPrimary)

                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.minus.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.minus.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
