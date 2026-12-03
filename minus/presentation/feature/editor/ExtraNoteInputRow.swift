import SwiftUI

/// Optional free-text note for the transaction being entered. Shown as a pill
/// beside the category field, so the two read as one row of inputs; the row
/// itself (and its collapse while there's no amount) belongs to
/// `CategoryInputRow`.
struct ExtraNoteInputRow: View {
    let viewModel: EditorViewModel
    @FocusState.Binding var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.alignleft")
                .font(.system(size: 14))
                .foregroundStyle(Color.minus.textSecondary)

            // Single line, hugging its content, exactly like the category
            // field: inline in the row, a wrapping note would push the numpad
            // down as you type. The whole note stays readable in the history.
            TextField("Note", text: Bindable(viewModel).extraNoteText)
                .font(.system(size: 15))
                .foregroundStyle(Color.minus.textPrimary)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .focused($isFocused)

            if isFocused {
                Button {
                    isFocused = false
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                }
                .transition(.scale.combined(with: .opacity))
            } else if !viewModel.extraNoteText.isEmpty {
                Button {
                    viewModel.extraNoteText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.minus.textSecondary)
                }
                .accessibilityLabel("Clear note")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: CategoryBadgeView.height)
        .background(Color.minus.surface)
        .clipShape(Capsule())
        // Narrower floor than the category field, which is the one that has to
        // stay comfortably typeable; focusing the note lets it take the row.
        .frame(minWidth: 88, maxWidth: isFocused ? .infinity : nil)
        .layoutPriority(1)
    }
}
