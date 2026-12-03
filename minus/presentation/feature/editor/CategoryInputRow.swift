import SwiftUI

struct CategoryInputRow: View {
    let viewModel: EditorViewModel
    /// Whether the note pill rides along to the left of the category field.
    var showsNote: Bool = false

    @FocusState private var isCategoryFocused: Bool
    @FocusState private var isNoteFocused: Bool

    /// Either field taking focus hands its space to the keyboard's business,
    /// so the chips step aside for both.
    private var isEditing: Bool { isCategoryFocused || isNoteFocused }

    private var showBadges: Bool {
        !isEditing && !viewModel.savedCategories.isEmpty
    }

    var body: some View {
        HStack(spacing: 8) {
            if showBadges {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(viewModel.savedCategories) { category in
                            CategoryBadgeView(
                                name: category.name,
                                isSelected: viewModel.categoryText == category.name,
                                onTap: { viewModel.selectCategory(category) }
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .defaultScrollAnchor(.trailing)
                .transition(.opacity)
            }

            if showsNote {
                ExtraNoteInputRow(viewModel: viewModel, isFocused: $isNoteFocused)
            }

            HStack(spacing: 6) {
                Image(systemName: "tag")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.minus.textSecondary)
                // Single line always; fixedSize makes the field hug its
                // content width instead of wrapping, so the capsule grows
                // wider as you type rather than growing taller.
                TextField("Category", text: Bindable(viewModel).categoryText)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.minus.textPrimary)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .focused($isCategoryFocused)
                    .onChange(of: viewModel.categoryText) { _, newValue in
                        let collapsed = SplitExpenseCalculator.collapsingPluses(newValue)
                        if collapsed != newValue { viewModel.categoryText = collapsed }
                    }

                if isCategoryFocused {
                    Button {
                        isCategoryFocused = false
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: CategoryBadgeView.height)
            .background(Color.minus.surface)
            .clipShape(Capsule())
            // No maxWidth cap when unfocused: the capsule sizes to its
            // content (via fixedSize above) down to this minimum, and
            // layoutPriority makes it win space over the chip scroll view
            // — which just shows fewer chips (still reachable by scrolling)
            // as the input claims more of the row instead of either
            // truncating the input or wrapping its text.
            .frame(minWidth: 140, maxWidth: isCategoryFocused ? .infinity : nil)
            .layoutPriority(1)
        }
        .animation(.easeInOut(duration: 0.2), value: isCategoryFocused)
        .animation(.easeInOut(duration: 0.2), value: isNoteFocused)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(height: viewModel.hasValue ? nil : 0, alignment: .top)
        .clipped()
        .opacity(viewModel.hasValue ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: viewModel.hasValue)
    }
}
