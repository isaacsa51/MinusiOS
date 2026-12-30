//
//  NumpadView.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 08/05/26.
//

import SwiftUI

struct NumpadView: View {
    let onButtonTapped: (NumpadButtonArgs) -> Void
    var onDeleteLongPressed: (() -> Void)? = nil

    let columnsMatrix: [[NumpadButtonArgs]] = [
        [
            NumpadButtonArgs(label: nil, icon: "divide", type: .op),
            NumpadButtonArgs(label: "7", icon: nil, type: .number),
            NumpadButtonArgs(label: "4", icon: nil, type: .number),
            NumpadButtonArgs(label: "1", icon: nil, type: .number),
            NumpadButtonArgs(label: "0", icon: nil, type: .number)
        ],
        [
            NumpadButtonArgs(label: nil, icon: "multiply", type: .op),
            NumpadButtonArgs(label: "8", icon: nil, type: .number),
            NumpadButtonArgs(label: "5", icon: nil, type: .number),
            NumpadButtonArgs(label: "2", icon: nil, type: .number),
            NumpadButtonArgs(label: ".", icon: nil, type: .action)
        ],
        [
            NumpadButtonArgs(label: nil, icon: "plus", type: .op),
            NumpadButtonArgs(label: "9", icon: nil, type: .number),
            NumpadButtonArgs(label: "6", icon: nil, type: .number),
            NumpadButtonArgs(label: "3", icon: nil, type: .number),
            NumpadButtonArgs(label: nil, icon: "equal", type: .op)
        ],
        [
            NumpadButtonArgs(label: nil, icon: "minus", type: .op),
            NumpadButtonArgs(label: nil, icon: "delete.left", type: .action),
            NumpadButtonArgs(label: nil, icon: "checkmark", isTall: true, type: .op)
        ]
    ]

    var body: some View {
        // Never taller than the keys want to be, but free to shrink when the
        // screen has less room than that.
        GeometryReader { geo in
            let keyHeight = NumpadMetrics.keyHeight(forHeight: geo.size.height)

            HStack(spacing: NumpadMetrics.spacing) {
                ForEach(columnsMatrix.indices, id: \.self) { colIndex in
                    VStack(spacing: NumpadMetrics.spacing) {
                        ForEach(columnsMatrix[colIndex]) { button in
                            NumpadButton(
                                label: button.label,
                                icon: button.icon,
                                type: button.type,
                                action: { onButtonTapped(button) },
                                onLongPress: button.icon == "delete.left" ? onDeleteLongPressed : nil
                            )
                            .frame(height: NumpadMetrics.height(
                                ofRows: button.isTall ? 3 : 1, keyHeight: keyHeight
                            ))
                        }
                    }
                }
            }
            .padding(.horizontal, NumpadMetrics.edgePadding)
        }
        .background(Color.minus.background)
    }
}

/// How big the keys are. They're round while the screen is narrow enough, as on
/// an iPhone held upright; anywhere wider they keep a sensible height and
/// stretch into capsules, instead of growing until they push everything else
/// off the screen.
enum NumpadMetrics {
    static let spacing: CGFloat = 12
    static let edgePadding: CGFloat = 16
    static let rows = 5
    static let columns = 4
    static let maxKeyHeight: CGFloat = 120
    static let minKeyHeight: CGFloat = 44

    static func height(ofRows count: Int, keyHeight: CGFloat) -> CGFloat {
        CGFloat(count) * keyHeight + CGFloat(count - 1) * spacing
    }

    static func keyHeight(forHeight height: CGFloat) -> CGFloat {
        max(0, (height - CGFloat(rows - 1) * spacing) / CGFloat(rows))
    }

    /// The height of the numpad above everything else on a screen this size.
    static func height(in screen: CGSize) -> CGFloat {
        let roundKey = (screen.width - edgePadding * 2 - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        // Landscape has less height to share, so the amount keeps more of it.
        let share = screen.width > screen.height ? 0.6 : 0.68
        let keyHeight = min(roundKey, maxKeyHeight, Self.keyHeight(forHeight: screen.height * share))
        return height(ofRows: rows, keyHeight: max(0, keyHeight))
    }

    /// The height of the numpad beside everything else, where it can use the
    /// whole screen. The keyboard may cover it, but never squash it.
    static func sideHeight(in screen: CGSize) -> CGFloat {
        max(screen.height - spacing, height(ofRows: rows, keyHeight: minKeyHeight))
    }
}
