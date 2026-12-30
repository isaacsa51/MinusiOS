import SwiftUI

/// The inputs that go with the amount, read from the right edge inwards: the
/// category field, the optional note, then the saved categories. They scroll
/// together as one strip.
///
/// Tapping a field opens it over the strip, from its own place out to the
/// whole width, and the category field also lists the saved categories above
/// it. The strip underneath only fades: adding and removing its contents would
/// make it scroll. The row keeps its height throughout, so nothing around it
/// moves.
struct CategoryInputRow: View {
    let viewModel: EditorViewModel
    /// Whether the note pill sits beside the category field.
    var showsNote: Bool = false
    /// The coordinate space of the screen the row sits in, whose top is as far
    /// up as the category list can go.
    let screenSpace: NamedCoordinateSpace

    @FocusState private var isCategoryFocused: Bool
    @FocusState private var isNoteFocused: Bool
    @State private var scrollPosition = ScrollPosition(edge: .trailing)
    @State private var rowFrame: CGRect = .zero
    /// Where each pill is in the row, to open its field from there.
    @State private var categoryPillFrame: CGRect = .zero
    @State private var notePillFrame: CGRect = .zero
    @AppStorage("sortCategoriesAlphabetically") private var sortAlphabetically = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let edgePadding: CGFloat = 16
    private let rowSpace = NamedCoordinateSpace.named("categoryInputRow")
    private let animation = Animation.smooth(duration: 0.25)

    private var isVisible: Bool { viewModel.hasValue }
    private var isTyping: Bool { isCategoryFocused || isNoteFocused }
    private var fullWidth: CGFloat { max(0, rowFrame.width - edgePadding * 2) }

    var body: some View {
        strip
            // Scoped to the fade: a pill that changes size while closing must
            // not slide the strip along with it.
            .animation(animation) { $0.opacity(isTyping ? 0 : 1) }
            .allowsHitTesting(!isTyping)
            // Each part hides itself: a "not hidden" on the whole row would
            // bring the closed fields back for VoiceOver.
            .accessibilityHidden(isTyping || !isVisible)
            .overlay(alignment: .leading) { fields }
            .coordinateSpace(rowSpace)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: screenSpace) } action: { rowFrame = $0 }
            .overlay(alignment: .top) { quickPick }
        .padding(.bottom, 4)
        .animation(animation, value: isCategoryFocused)
        .animation(animation, value: isNoteFocused)
        .opacity(isVisible ? 1 : 0)
        .offset(y: isVisible || reduceMotion ? 0 : 12)
        .animation(animation, value: isVisible)
        .allowsHitTesting(isVisible)
        .onChange(of: viewModel.categoryText) { _, newValue in
            let collapsed = SplitExpenseCalculator.collapsingPluses(newValue)
            if collapsed != newValue { viewModel.categoryText = collapsed }
        }
        .onChange(of: isVisible) { _, visible in
            if visible {
                scrollPosition.scrollTo(edge: .trailing)
            } else {
                stopTyping()
            }
        }
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                badges

                if showsNote {
                    InputPill(
                        placeholder: "Note",
                        systemImage: "text.alignleft",
                        text: viewModel.extraNoteText,
                        onTap: { isNoteFocused = true },
                        clearLabel: "Clear note",
                        onClear: { viewModel.extraNoteText = "" }
                    )
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: rowSpace) } action: {
                        notePillFrame = $0
                    }
                }

                InputPill(
                    placeholder: "Category",
                    systemImage: "tag",
                    text: viewModel.categoryText,
                    onTap: { isCategoryFocused = true }
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: rowSpace) } action: {
                    categoryPillFrame = $0
                }
            }
            .frame(minWidth: fullWidth, alignment: .trailing)
            .frame(height: InputPillField.height)
            .padding(.horizontal, edgePadding)
        }
        .defaultScrollAnchor(.trailing)
        .scrollPosition($scrollPosition)
    }

    // MARK: - Fields

    /// Always there, even closed, so there is something to give the focus to.
    private var fields: some View {
        ZStack(alignment: .leading) {
            if showsNote {
                InputPillField(
                    placeholder: "Note",
                    systemImage: "text.alignleft",
                    text: Bindable(viewModel).extraNoteText,
                    isFocused: $isNoteFocused
                )
                .modifier(OpeningField(
                    isOpen: isNoteFocused, closed: notePillFrame,
                    openWidth: fullWidth, edgePadding: edgePadding, animation: animation
                ))
            }

            InputPillField(
                placeholder: "Category",
                systemImage: "tag",
                text: Bindable(viewModel).categoryText,
                isFocused: $isCategoryFocused,
                capitalization: .words
            )
            .modifier(OpeningField(
                isOpen: isCategoryFocused, closed: categoryPillFrame,
                openWidth: fullWidth, edgePadding: edgePadding, animation: animation
            ))
        }
    }

    private var badges: some View {
        HStack(spacing: 6) {
            // Most used first in the list, so last here: next to the fields.
            ForEach(viewModel.savedCategories.reversed()) { category in
                CategoryBadgeView(
                    name: category.name,
                    isSelected: viewModel.categoryText == category.name,
                    onTap: {
                        withAnimation(animation) { viewModel.selectCategory(category) }
                    }
                )
            }
        }
    }

    // MARK: - Category list

    /// Fills the screen above the row while typing, so a tap there finishes it.
    /// For the category field, the list sits at the bottom of that space.
    @ViewBuilder
    private var quickPick: some View {
        if isTyping {
            let categories = isCategoryFocused
                ? viewModel.quickPickCategories(alphabetically: sortAlphabetically)
                : []
            let available = max(0, rowFrame.minY)

            ZStack(alignment: .bottom) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: stopTyping)
                    .accessibilityHidden(true)

                if !categories.isEmpty {
                    CategoryQuickPick(
                        categories: categories,
                        selectedName: viewModel.categoryText,
                        // On an iPad there's room for the whole list, but it would
                        // cover the amount.
                        maxHeight: min(available - 16, 360),
                        sortAlphabetically: $sortAlphabetically,
                        onPick: pick
                    )
                    .padding(.horizontal, edgePadding)
                    .padding(.bottom, 8)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .scale(scale: 0.96, anchor: .bottom).combined(with: .opacity)
                    )
                }
            }
            .frame(height: available)
            .offset(y: -available)
            .transition(.opacity)
        }
    }

    private func pick(_ category: Category) {
        viewModel.selectCategory(category)
        // A split still short of a category leaves a plus at the end, waiting
        // for the next one.
        if !viewModel.categoryText.hasSuffix("+") { stopTyping() }
    }

    private func stopTyping() {
        isCategoryFocused = false
        isNoteFocused = false
    }
}

/// Uncovers a field from where its pill is out to the whole row, and back. The
/// field itself never moves or changes size; only the capsule it is seen
/// through does.
private struct OpeningField: ViewModifier {
    let isOpen: Bool
    let closed: CGRect
    let openWidth: CGFloat
    let edgePadding: CGFloat
    let animation: Animation

    private var window: CapsuleWindow {
        guard !isOpen else { return CapsuleWindow() }
        return CapsuleWindow(
            leading: closed.minX - edgePadding,
            trailing: edgePadding + openWidth - closed.maxX,
            vertical: (InputPillField.height - CategoryBadgeView.height) / 2
        )
    }

    func body(content: Content) -> some View {
        content
            .frame(width: openWidth, height: InputPillField.height)
            .animation(animation) {
                $0
                    .clipShape(window)
                    .opacity(isOpen ? 1 : 0)
            }
            .padding(.horizontal, edgePadding)
            .allowsHitTesting(isOpen)
            .accessibilityHidden(!isOpen)
    }
}

/// A capsule set in from the edges of its frame.
private struct CapsuleWindow: Shape {
    var leading: CGFloat = 0
    var trailing: CGFloat = 0
    var vertical: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(leading, AnimatablePair(trailing, vertical)) }
        set {
            leading = newValue.first
            trailing = newValue.second.first
            vertical = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // A pill can be scrolled partly out of the row, but not its field.
        let minX = min(max(rect.minX + leading, rect.minX), rect.maxX)
        let maxX = max(min(rect.maxX - trailing, rect.maxX), minX)
        return Capsule().path(in: CGRect(
            x: minX, y: rect.minY + vertical,
            width: maxX - minX, height: max(0, rect.height - vertical * 2)
        ))
    }
}
