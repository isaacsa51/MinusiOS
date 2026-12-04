import SwiftUI

/// A one-time callout pointing at something the user hasn't met yet.
///
/// Each tip owns a flag of its own, so dismissing one never silences another,
/// and a tip that has been dismissed costs nothing: it renders no view at all
/// rather than an invisible one.
struct HintTip: View {
    let icon: String
    let text: LocalizedStringKey
    /// The `@AppStorage` key that remembers this particular tip.
    let storageKey: String

    @AppStorage private var isDismissed: Bool

    init(icon: String, text: LocalizedStringKey, storageKey: String) {
        self.icon = icon
        self.text = text
        self.storageKey = storageKey
        self._isDismissed = AppStorage(wrappedValue: false, storageKey)
    }

    var body: some View {
        if !isDismissed {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.minus.primaryAction)

                Text(text)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.minus.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { isDismissed = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.minus.textSecondary)
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss tip")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.minus.primaryAction.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

/// The tips the app shows, so their keys live in one place rather than as
/// loose strings at each call site.
enum HintTipKey {
    static let editorCategories = "hintEditorCategories"
    static let analyticsGraph = "hintAnalyticsGraph"
    static let historyRecurring = "hintHistoryRecurring"
    static let subscriptionsDue = "hintSubscriptionsDue"

    /// Every tip, so the feature lab can bring them all back without having to
    /// be told about each new one.
    static let all = [editorCategories, analyticsGraph, historyRecurring, subscriptionsDue]
}
