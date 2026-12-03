import SwiftUI

/// Shows how a split lines up while it's being typed: which amount lands on
/// which category, and where a side is still missing.
///
/// It is the only feedback that `+` has stopped meaning "add" and started
/// meaning "split", so it appears as soon as the category field names more
/// than one.
struct SplitPreviewStrip: View {
    let parts: [SplitPreviewPart]
    let currencySymbol: String

    private var isBalanced: Bool {
        parts.allSatisfy { $0.category != nil && $0.amount != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isBalanced ? Color.minus.primaryAction : Color.minus.expensePill)

                Text(isBalanced
                     ? String(localized: "Splitting this expense")
                     : String(localized: "Give each category its own amount"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.minus.textSecondary)

                Spacer(minLength: 0)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(parts) { part in
                        HStack(spacing: 4) {
                            Text(part.category ?? String(localized: "—"))
                                .foregroundStyle(
                                    part.category == nil
                                        ? Color.minus.textSecondary
                                        : Color.minus.textPrimary
                                )
                            Text(part.amount.map { amountText($0) } ?? String(localized: "—"))
                                .fontWeight(.semibold)
                                .foregroundStyle(
                                    part.amount == nil
                                        ? Color.minus.textSecondary
                                        : Color.minus.textPrimary
                                )
                        }
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.minus.surface)
                        .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func amountText(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return "\(currencySymbol)\(formatter.string(from: value as NSDecimalNumber) ?? "0")"
    }
}
