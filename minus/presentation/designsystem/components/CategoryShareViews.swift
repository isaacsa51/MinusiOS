//
//  CategoryShareViews.swift
//  minus
//

import SwiftUI
import Charts

/// One category's slice of a total, ready to draw.
struct CategoryShare: Identifiable {
    var id: String { name }
    let name: String
    let amount: Decimal
    let amountText: String
    let color: Color

    var value: Double { NSDecimalNumber(decimal: amount).doubleValue }
}

/// A single bar split by category, with a legend of percentages under it.
struct CategoryShareBar: View {
    let shares: [CategoryShare]

    private var total: Double { shares.reduce(0) { $0 + $1.value } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geometry in
                let spacing: CGFloat = 2
                let width = geometry.size.width - spacing * CGFloat(max(0, shares.count - 1))
                HStack(spacing: spacing) {
                    ForEach(shares) { share in
                        Rectangle()
                            .fill(share.color)
                            .frame(width: max(0, width * fraction(of: share)))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            .accessibilityHidden(true)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(shares) { share in
                    HStack(spacing: 6) {
                        Circle().fill(share.color).frame(width: 8, height: 8)
                        Text(share.name)
                            .foregroundStyle(Color.minus.textPrimary)
                            .lineLimit(1)
                        Text(fraction(of: share), format: .percent.precision(.fractionLength(0)))
                            .foregroundStyle(Color.minus.textSecondary)
                            .fixedSize()
                    }
                    .font(.footnote)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func fraction(of share: CategoryShare) -> Double {
        total > 0 ? share.value / total : 0
    }
}

/// One vertical bar per category, scrolling sideways once they stop fitting.
struct CategoryBarChart: View {
    let shares: [CategoryShare]
    private let minimumColumnWidth: CGFloat = 76

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.horizontal, showsIndicators: false) {
                chart
                    .frame(width: max(geometry.size.width, minimumColumnWidth * CGFloat(shares.count)))
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .frame(height: 220)
    }

    private var chart: some View {
        Chart(shares) { share in
            BarMark(
                x: .value("Category", share.name),
                y: .value("Amount", share.value),
                width: .ratio(0.5)
            )
            .foregroundStyle(share.color)
            .cornerRadius(8)
            .annotation(position: .top) {
                Text(share.amountText)
                    .font(.caption)
                    .foregroundStyle(Color.minus.textSecondary)
            }
            .accessibilityLabel(share.name)
            .accessibilityValue(share.amountText)
        }
        .chartXScale(domain: shares.map(\.name))
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    Text(value.as(String.self) ?? "")
                        .font(.caption)
                        .foregroundStyle(Color.minus.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: minimumColumnWidth)
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Color.minus.divider)
            }
        }
    }
}
