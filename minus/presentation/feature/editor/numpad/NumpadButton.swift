//
//  NumpadButton.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import SwiftUI

enum NumpadButtonType {
    case number
    case op
    case action
}

struct NumpadButtonArgs: Identifiable {
    let id = UUID()
    let label: String?
    let icon: String?
    var isTall: Bool = false
    let type: NumpadButtonType
}

struct NumpadButton: View {
    let label: String?
    let icon: String?
    let type: NumpadButtonType
    var isTall: Bool = false
    let action: () -> Void
    var onLongPress: (() -> Void)? = nil

    /// Bumped on every press so `minusTapFeedback` fires again even when the
    /// same key is hit twice in a row.
    @State private var taps = 0

    var body: some View {
        if isTall {
            buttonContent
        } else {
            buttonContent.aspectRatio(1, contentMode: .fit)
        }
    }

    private var buttonContent: some View {
        Button {
            taps += 1
            action()
        } label: {
            Group {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 28, weight: .semibold))
                } else if let label = label {
                    Text(label)
                        .font(.system(size: 34, weight: .regular))
                }
            }
            .foregroundStyle(buttonForegroundColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .minusGlassEffect(tint: buttonBackgroundColor.opacity(tintOpacity), in: Capsule())
        }
        // The glass is clipped to the capsule, so the hit area follows it too
        // instead of the square the solid background used to cover.
        .contentShape(Capsule())
        .minusTapFeedback(trigger: taps)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in onLongPress?() }
        )
    }

    /// How much of the key's own colour sits on top of the glass. Numbers and
    /// actions match the budget pill; operators keep a stronger tint so they
    /// stay the prominent keys now that the opaque fill is gone.
    private var tintOpacity: Double {
        switch type {
        case .number, .action:
            return 0.15
        case .op:
            return 0.35
        }
    }

    private var buttonBackgroundColor: Color {
        switch type {
        case .number:
            return Color.minus.surface
        case .action:
            return Color.minus.surfaceSecondary
        case .op:
            return Color.minus.primaryAction
        }
    }

    private var buttonForegroundColor: Color {
        switch type {
        case .action:
            return Color.minus.textPrimary
        case .number, .op:
            return Color.minus.textPrimary
        }
    }
}
