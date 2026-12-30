//
//  CategoryQuickPick.swift
//  minus
//

import SwiftUI

/// The saved categories as a list to pick from, shown above the field being
/// typed in. As tall as it needs to be, up to `maxHeight`.
struct CategoryQuickPick: View {
    let categories: [Category]
    let selectedName: String
    let maxHeight: CGFloat
    @Binding var sortAlphabetically: Bool
    let onPick: (Category) -> Void

    private let rowHeight: CGFloat = 44
    private let headerHeight: CGFloat = 40

    private var listHeight: CGFloat {
        let full = CGFloat(categories.count) * rowHeight
        let available = max(0, maxHeight - headerHeight)
        guard full > available else { return full }
        // Cut through the middle of a row, so it shows that there are more.
        return max(rowHeight, ((available / rowHeight - 0.5).rounded(.down) + 0.5) * rowHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Categories")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.minus.textSecondary)

                Spacer()

                Button {
                    withAnimation(.smooth(duration: 0.25)) { sortAlphabetically.toggle() }
                } label: {
                    Image(systemName: "textformat")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(
                            sortAlphabetically ? Color.minus.primaryAction : Color.minus.textSecondary
                        )
                        .frame(width: 44, height: headerHeight)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Sort alphabetically")
                .accessibilityAddTraits(sortAlphabetically ? .isSelected : [])
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .frame(height: headerHeight)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(categories) { category in
                        row(category)
                    }
                }
            }
            .frame(height: listHeight)
            // Looking through the list must not put the keyboard away.
            .scrollDismissesKeyboard(.never)
            .scrollBounceBehavior(.basedOnSize)
        }
        .buttonStyle(.plain)
        .background(Color.minus.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 16, y: 4)
    }

    private func row(_ category: Category) -> some View {
        let isSelected = category.name == selectedName
        return Button {
            onPick(category)
        } label: {
            HStack {
                Text(verbatim: category.name)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.minus.textPrimary)
                    .lineLimit(1)

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.minus.primaryAction)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
