//
//  BudgetPillView.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 09/05/26.
//

import SwiftUI

struct BudgetPillView: View {
    var title: String = "For today"
    /// Second line under the title — used for the undecided-surplus prompt.
    var subtitle: String? = nil
    var amount: String = "1,270.23"
    var pillColor: Color = Color.minus.primaryAction
    var progress: Double = 0.0
    var isExceeded: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Progress fill
                Rectangle()
                    .fill(pillColor.opacity(0.35))
                    .frame(width: geo.size.width * min(CGFloat(progress), 1.0))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // A sliver of progress must follow the pill's rounded end.
                    .clipShape(Capsule())

                // Border
                Capsule()
                    .stroke(pillColor.opacity(0.5), lineWidth: 1)

                // Content
                if isExceeded {
                    Text("Budget exceeded")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(pillColor)
                } else {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color.minus.textPrimary.opacity(0.8))

                            if let subtitle {
                                Text(subtitle)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(pillColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        }

                        Spacer(minLength: 8)

                        Text(amount)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.minus.textPrimary)
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .frame(height: subtitle == nil ? 44 : 56)
        .minusGlassEffect(tint: pillColor.opacity(0.15), in: Capsule())
        .animation(.easeInOut(duration: 0.3), value: progress)
    }
}

#Preview {
    ZStack {
        LinearGradient(colors: [.blue, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
        VStack(spacing: 12) {
            BudgetPillView(title: "For today", amount: "$1,270.23", pillColor: Color.minus.success, progress: 0.2)
            BudgetPillView(title: "For today", amount: "$500.00", pillColor: .yellow, progress: 0.5)
            BudgetPillView(title: "For today", amount: "$100.00", pillColor: .orange, progress: 0.8)
            BudgetPillView(title: "Budget exceeded", amount: "$0", pillColor: .red, progress: 1.0, isExceeded: true)
        }
        .padding()
    }
}
