//
//  InputPill.swift
//  minus
//

import SwiftUI

/// The closed form of an `InputPillField`: a capsule that hugs its text, or
/// the placeholder while there is none.
struct InputPill: View {
    let placeholder: LocalizedStringKey
    let systemImage: String
    let text: String
    let onTap: () -> Void
    /// Set to offer a clear button while there is text.
    var clearLabel: LocalizedStringKey? = nil
    var onClear: () -> Void = {}

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onTap) {
                HStack(spacing: 6) {
                    Image(systemName: systemImage)
                        .font(.system(size: 14))
                        .foregroundStyle(Color.minus.textSecondary)
                        .accessibilityHidden(true)

                    (text.isEmpty ? Text(placeholder) : Text(verbatim: text))
                        .font(InputPillField.font)
                        .foregroundStyle(
                            text.isEmpty
                                ? Color.minus.textSecondary.opacity(0.6)
                                : Color.minus.textPrimary
                        )
                        .lineLimit(1)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(placeholder))
            .accessibilityValue(Text(verbatim: text))

            if let clearLabel, !text.isEmpty {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.minus.textSecondary)
                }
                .accessibilityLabel(clearLabel)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .frame(height: CategoryBadgeView.height)
        .background(Color.minus.surface, in: Capsule())
    }
}

/// A one-line text field in a capsule as wide as it is given, with a button to
/// finish typing.
struct InputPillField: View {
    static let height: CGFloat = 44
    static let font = Font.system(size: 15)

    let placeholder: LocalizedStringKey
    let systemImage: String
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    var capitalization: TextInputAutocapitalization = .sentences

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 14))
                .foregroundStyle(Color.minus.textSecondary)
                .accessibilityHidden(true)

            TextField(placeholder, text: $text)
                .font(Self.font)
                .foregroundStyle(Color.minus.textPrimary)
                .textInputAutocapitalization(capitalization)
                .submitLabel(.done)
                .focused($isFocused)

            Button {
                isFocused = false
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.minus.primaryAction)
                    .frame(width: 32, height: 32)
                    .background(Color.minus.primaryAction.opacity(0.18), in: Circle())
                    .contentShape(Circle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.minus.surface, in: Capsule())
    }
}
