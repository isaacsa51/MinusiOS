import SwiftUI

/// Live feedback under the category field: how full the typed category's limit
/// already is, and whether the amount on the numpad would push it over.
///
/// It only appears once there is an amount and a category with a limit, so it
/// never takes space from the numpad for nothing.
struct CategoryLimitStrip: View {
    let status: CategoryLimitStatus
    let pending: Decimal?
    let currencySymbol: String

    private var overBy: Decimal? { status.overBy(pending: pending) }

    private var tint: Color {
        if overBy != nil { return Color.minus.destructive }
        switch status.pace {
        case .onTrack: return Color.minus.primaryAction
        case .ahead: return Color.minus.expensePill
        case .over: return Color.minus.destructive
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: overBy != nil ? "exclamationmark.triangle.fill" : "gauge.with.needle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)

                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.minus.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 0)
            }

            // The bar includes what's being typed, so it fills as you go.
            ProgressView(value: status.projectedFraction(pending: pending))
                .tint(tint)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var label: String {
        if let overBy {
            return String(localized: "\(status.name): \(amountText(overBy)) over the limit")
        }

        let left = status.remaining - (pending ?? 0)
        if left < 0 {
            return String(localized: "\(status.name): limit reached")
        }
        return String(localized: "\(status.name): \(amountText(left)) left")
    }

    private func amountText(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        let magnitude = value < 0 ? -value : value
        let formatted = formatter.string(from: magnitude as NSDecimalNumber) ?? "0"
        return "\(currencySymbol)\(formatted)"
    }
}
